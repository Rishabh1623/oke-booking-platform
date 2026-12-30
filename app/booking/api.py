"""The booking API."""

from contextlib import asynccontextmanager
from datetime import date, datetime, time, timedelta, timezone
from typing import Annotated
from uuid import UUID, uuid4

from fastapi import FastAPI, Header, HTTPException, Request
from fastapi.responses import JSONResponse
from psycopg.errors import ExclusionViolation, UniqueViolation
from psycopg.rows import dict_row
from pydantic import AwareDatetime, BaseModel, Field

from . import db, security, slots

REMIND_BEFORE = timedelta(hours=24)

pool = db.make_pool(max_size=10)


@asynccontextmanager
async def lifespan(_: FastAPI):
    pool.open()
    yield
    pool.close()


app = FastAPI(title="Booking API", lifespan=lifespan)

BusinessKey = Annotated[str, Header(alias="X-Business-Key")]
BookingCode = Annotated[str, Header(alias="X-Booking-Code")]
Name = Annotated[str, Field(min_length=1, max_length=100)]


class StaffIn(BaseModel):
    name: Name


class OpenTime(BaseModel):
    weekday: int = Field(ge=1, le=7, description="1 is Monday, 7 is Sunday")
    opens_at: time
    closes_at: time


class BookingIn(BaseModel):
    staff_id: UUID
    starts_at: AwareDatetime
    name: Name
    email: str = Field(max_length=254, pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


class MoveIn(BaseModel):
    starts_at: AwareDatetime


class SlotTaken(Exception):
    pass


@app.exception_handler(SlotTaken)
def slot_taken(_: Request, __: SlotTaken):
    return JSONResponse({"detail": "This slot is taken. Please pick another slot."}, 409)


@app.exception_handler(db.DatabaseUnavailable)
def database_unavailable(_: Request, __: db.DatabaseUnavailable):
    return JSONResponse(
        {"detail": "Please try again in a moment."}, 503, headers={"Retry-After": "5"}
    )


# Helpers


def get_business(conn, business_id: UUID, key: str | None = None) -> dict:
    """Finds the business. With a key, also checks that the caller may manage it."""
    row = conn.cursor(row_factory=dict_row).execute(
        "select id, name, timezone, slot_minutes, key_hash from businesses where id = %s",
        (business_id,),
    ).fetchone()
    if row is None:
        raise HTTPException(404, "Business not found.")
    if key is not None and not security.matches(key, row["key_hash"]):
        raise HTTPException(401, "Wrong business key.")
    return row


def get_booking(conn, booking_id: UUID, code: str) -> dict:
    """Finds a booking and locks it. A wrong code looks the same as no booking."""
    row = conn.cursor(row_factory=dict_row).execute(
        """select id, staff_id, starts_at, ends_at, status, code_hash
           from bookings where id = %s for update""",
        (booking_id,),
    ).fetchone()
    if row is None or not security.matches(code, row["code_hash"]):
        raise HTTPException(404, "Booking not found.")
    return row


def check_can_change(booking: dict) -> None:
    if booking["starts_at"] <= datetime.now(timezone.utc):
        raise HTTPException(409, "This booking has already started.")


def get_hours(conn) -> list[tuple[int, time, time]]:
    return conn.execute(
        "select weekday, opens_at, closes_at from opening_hours order by weekday, opens_at"
    ).fetchall()


def check_slot(conn, business: dict, starts_at: datetime) -> datetime:
    """Refuses times the business does not offer. Returns the end of the slot."""
    offered = slots.is_slot(
        starts_at, get_hours(conn), business["timezone"], business["slot_minutes"]
    )
    if not offered or starts_at <= datetime.now(timezone.utc):
        raise HTTPException(422, "The business does not offer this slot.")
    return starts_at + timedelta(minutes=business["slot_minutes"])


def show(booking: dict) -> dict:
    return {key: booking[key] for key in ("id", "staff_id", "starts_at", "ends_at", "status")}


# Health


@app.get("/healthz")
async def healthz():
    # Does not check the database. Restarting the API would not fix a database problem.
    return {"status": "ok"}


# For everyone


@app.get("/businesses/{business_id}/staff")
def list_staff(business_id: UUID):
    def work(conn):
        get_business(conn, business_id)
        return conn.cursor(row_factory=dict_row).execute(
            "select id, name from staff order by name, id"
        ).fetchall()

    return db.run(pool, business_id, work)


@app.get("/businesses/{business_id}/slots")
def list_free_slots(business_id: UUID, staff_id: UUID, day: date):
    """Free slots for one person on one day. The day is local to the business."""

    def work(conn):
        business = get_business(conn, business_id)
        starts = slots.slots_on(
            day, get_hours(conn), business["timezone"], business["slot_minutes"]
        )
        if not starts:
            return []
        length = timedelta(minutes=business["slot_minutes"])
        busy = conn.execute(
            """select starts_at, ends_at from bookings
               where staff_id = %s and status = 'booked'
                 and starts_at < %s and ends_at > %s""",
            (staff_id, starts[-1] + length, starts[0]),
        ).fetchall()
        now = datetime.now(timezone.utc)
        return [
            start
            for start in starts
            if start > now and not any(start < b_end and start + length > b_start for b_start, b_end in busy)
        ]

    return {"free": db.run(pool, business_id, work)}


@app.post("/businesses/{business_id}/bookings", status_code=201)
def book(business_id: UUID, wanted: BookingIn):
    """Books a slot. The code in the answer is shown only once."""
    # Made before the first try, so a second try can see if the first one worked.
    booking_id = uuid4()
    code = security.new_secret()

    def find(conn):
        return conn.cursor(row_factory=dict_row).execute(
            "select id, staff_id, starts_at, ends_at, status from bookings where id = %s",
            (booking_id,),
        ).fetchone()

    def work(conn):
        business = get_business(conn, business_id)
        if booking := find(conn):
            return booking
        if not conn.execute("select from staff where id = %s", (wanted.staff_id,)).rowcount:
            raise HTTPException(404, "Staff member not found.")
        ends_at = check_slot(conn, business, wanted.starts_at)

        email = wanted.email.lower()
        conn.execute(
            """insert into customers (business_id, name, email) values (%s, %s, %s)
               on conflict (business_id, email) do nothing""",
            (business_id, wanted.name, email),
        )
        customer_id = conn.execute(
            "select id from customers where email = %s", (email,)
        ).fetchone()[0]

        # The database refuses this if the slot is taken, even when many people try at once.
        conn.execute(
            """insert into bookings
                 (id, business_id, staff_id, customer_id, starts_at, ends_at, code_hash)
               values (%s, %s, %s, %s, %s, %s, %s)""",
            (booking_id, business_id, wanted.staff_id, customer_id,
             wanted.starts_at, ends_at, security.hash_secret(code)),
        )
        conn.execute(
            "insert into reminders (business_id, booking_id, due_at) values (%s, %s, %s)",
            (business_id, booking_id, wanted.starts_at - REMIND_BEFORE),
        )
        return find(conn)

    try:
        booking = db.run(pool, business_id, work)
    except (ExclusionViolation, UniqueViolation):
        # Our own first try may have taken the slot just before the connection broke.
        booking = db.run(pool, business_id, find)
        if booking is None:
            raise SlotTaken
    return {**show(booking), "code": code}


# For the customer, with the booking code


@app.get("/businesses/{business_id}/bookings/{booking_id}")
def see_booking(business_id: UUID, booking_id: UUID, code: BookingCode):
    return show(db.run(pool, business_id, lambda conn: get_booking(conn, booking_id, code)))


@app.post("/businesses/{business_id}/bookings/{booking_id}/move")
def move_booking(business_id: UUID, booking_id: UUID, wanted: MoveIn, code: BookingCode):
    def work(conn):
        business = get_business(conn, business_id)
        booking = get_booking(conn, booking_id, code)
        if booking["status"] != "booked":
            raise HTTPException(409, "This booking is cancelled.")
        check_can_change(booking)
        if booking["starts_at"] == wanted.starts_at:
            return booking
        ends_at = check_slot(conn, business, wanted.starts_at)
        conn.execute(
            "update bookings set starts_at = %s, ends_at = %s where id = %s",
            (wanted.starts_at, ends_at, booking_id),
        )
        conn.execute(
            "update reminders set due_at = %s, sent_at = null where booking_id = %s",
            (wanted.starts_at - REMIND_BEFORE, booking_id),
        )
        return {**booking, "starts_at": wanted.starts_at, "ends_at": ends_at}

    try:
        return show(db.run(pool, business_id, work))
    except ExclusionViolation:
        raise SlotTaken


@app.post("/businesses/{business_id}/bookings/{booking_id}/cancel")
def cancel_booking(business_id: UUID, booking_id: UUID, code: BookingCode):
    def work(conn):
        booking = get_booking(conn, booking_id, code)
        if booking["status"] == "booked":
            check_can_change(booking)
            conn.execute("update bookings set status = 'cancelled' where id = %s", (booking_id,))
        return {**booking, "status": "cancelled"}

    return show(db.run(pool, business_id, work))


# For the business, with the business key


@app.post("/businesses/{business_id}/staff", status_code=201)
def add_staff(business_id: UUID, staff: StaffIn, key: BusinessKey):
    staff_id = uuid4()

    def work(conn):
        get_business(conn, business_id, key)
        conn.execute(
            "insert into staff (id, business_id, name) values (%s, %s, %s) on conflict (id) do nothing",
            (staff_id, business_id, staff.name),
        )
        return {"id": staff_id, "name": staff.name}

    return db.run(pool, business_id, work)


@app.get("/businesses/{business_id}/opening-hours")
def list_opening_hours(business_id: UUID):
    def work(conn):
        business = get_business(conn, business_id)
        return {
            "timezone": business["timezone"],
            "slot_minutes": business["slot_minutes"],
            "hours": [
                {"weekday": weekday, "opens_at": opens_at, "closes_at": closes_at}
                for weekday, opens_at, closes_at in get_hours(conn)
            ],
        }

    return db.run(pool, business_id, work)


@app.put("/businesses/{business_id}/opening-hours", status_code=204)
def set_opening_hours(business_id: UUID, hours: list[OpenTime], key: BusinessKey):
    """Replaces all open times. Existing bookings stay as they are."""
    rows = sorted((h.weekday, h.opens_at, h.closes_at) for h in hours)
    if any(opens.tzinfo or closes.tzinfo for _, opens, closes in rows):
        raise HTTPException(422, "Open times must be local, without a time zone.")
    if any(closes <= opens for _, opens, closes in rows):
        raise HTTPException(422, "Closing time must be after opening time.")
    if any(a[0] == b[0] and b[1] < a[2] for a, b in zip(rows, rows[1:])):
        raise HTTPException(422, "Open times on the same day must not overlap.")

    def work(conn):
        get_business(conn, business_id, key)
        conn.execute("delete from opening_hours")
        with conn.cursor() as cursor:
            cursor.executemany(
                "insert into opening_hours values (%s, %s, %s, %s)",
                [(business_id, *row) for row in rows],
            )

    db.run(pool, business_id, work)


@app.get("/businesses/{business_id}/bookings")
def list_bookings(business_id: UUID, key: BusinessKey, day: date):
    """All bookings on one day, with customer details. The day is local to the business."""

    def work(conn):
        business = get_business(conn, business_id, key)
        return conn.cursor(row_factory=dict_row).execute(
            """select b.id, b.staff_id, b.starts_at, b.ends_at, b.status,
                      c.name as customer_name, c.email as customer_email
               from bookings b join customers c on c.id = b.customer_id
               where b.starts_at >= %(day)s::timestamp at time zone %(tz)s
                 and b.starts_at < (%(day)s::timestamp + interval '1 day') at time zone %(tz)s
               order by b.starts_at, b.id""",
            {"day": day, "tz": business["timezone"]},
        ).fetchall()

    return db.run(pool, business_id, work)
