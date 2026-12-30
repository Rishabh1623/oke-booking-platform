from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from time import monotonic
from uuid import uuid4

import psycopg

from booking import api


def code_of(booking):
    return {"X-Booking-Code": booking["code"]}


def test_book_a_slot(shop):
    assert len(shop.free()) == 6
    answer = shop.book(shop.at(9))
    assert answer.status_code == 201
    assert answer.json()["status"] == "booked"
    assert shop.at(9) not in shop.free()
    assert len(shop.free()) == 5


def test_a_taken_slot_is_refused(shop):
    assert shop.book(shop.at(9)).status_code == 201
    answer = shop.book(shop.at(9), email="other@example.com")
    assert answer.status_code == 409
    assert "pick another slot" in answer.json()["detail"]


def test_many_people_want_one_slot(shop, admin):
    with ThreadPoolExecutor(30) as people:
        answers = list(people.map(lambda n: shop.book(shop.at(9), f"p{n}@example.com").status_code, range(30)))
    assert sorted(answers) == [201] + [409] * 29
    # Refused bookings leave nothing behind.
    assert admin.execute("select count(*) from customers where business_id = %s", (shop.id,)).fetchone()[0] == 1


def test_only_offered_slots(shop):
    assert shop.book(shop.at(8, 30)).status_code == 422  # Before opening.
    assert shop.book(shop.at(12)).status_code == 422  # At closing.
    assert shop.book(shop.at(9, 10)).status_code == 422  # Between slots.
    assert shop.book(shop.at(9) + timedelta(days=1)).status_code == 422  # Closed day.
    assert shop.book(shop.at(9) - timedelta(days=70)).status_code == 422  # In the past.


def test_bad_input(shop):
    assert shop.book(shop.at(9), email="not-an-email").status_code == 422
    assert shop.book(shop.at(9).replace(tzinfo=None)).status_code == 422
    assert shop.book(shop.at(9), staff=str(uuid4())).status_code == 404
    assert shop.client.get(f"/businesses/{uuid4()}/staff").status_code == 404


def test_customer_can_see_move_and_cancel(shop):
    booking = shop.book(shop.at(9)).json()
    url = f"{shop.url}/bookings/{booking['id']}"
    assert shop.client.get(url, headers=code_of(booking)).json()["status"] == "booked"

    moved = shop.client.post(f"{url}/move", json={"starts_at": shop.at(10).isoformat()}, headers=code_of(booking))
    assert moved.status_code == 200
    assert shop.at(9) in shop.free() and shop.at(10) not in shop.free()

    assert shop.client.post(f"{url}/cancel", headers=code_of(booking)).json()["status"] == "cancelled"
    assert shop.client.post(f"{url}/cancel", headers=code_of(booking)).status_code == 200
    assert shop.book(shop.at(10)).status_code == 201
    again = shop.client.post(f"{url}/move", json={"starts_at": shop.at(11).isoformat()}, headers=code_of(booking))
    assert again.status_code == 409


def test_cannot_move_to_a_taken_or_closed_slot(shop):
    booking = shop.book(shop.at(9)).json()
    shop.book(shop.at(10))
    url = f"{shop.url}/bookings/{booking['id']}"
    for start, status in ((shop.at(10), 409), (shop.at(13), 422)):
        answer = shop.client.post(f"{url}/move", json={"starts_at": start.isoformat()}, headers=code_of(booking))
        assert answer.status_code == status
    see = shop.client.get(url, headers=code_of(booking)).json()
    assert datetime.fromisoformat(see["starts_at"]) == shop.at(9)


def test_cannot_change_a_booking_that_has_started(shop, admin):
    booking = shop.book(shop.at(9)).json()
    admin.execute(
        "update bookings set starts_at = now() - interval '5 min', ends_at = now() + interval '25 min' where id = %s",
        (booking["id"],),
    )
    url = f"{shop.url}/bookings/{booking['id']}"
    assert shop.client.post(f"{url}/cancel", headers=code_of(booking)).status_code == 409


def test_wrong_code(shop):
    booking = shop.book(shop.at(9)).json()
    other = shop.book(shop.at(10)).json()
    url = f"{shop.url}/bookings/{booking['id']}"
    assert shop.client.get(url, headers=code_of(other)).status_code == 404
    assert shop.client.post(f"{url}/cancel", headers=code_of(other)).status_code == 404
    assert shop.client.get(url).status_code == 422  # No code at all.


def test_business_key_is_needed(shop, other_shop):
    day = {"day": str(shop.monday)}
    for headers, status in (({}, 422), ({"X-Business-Key": "wrong"}, 401), (other_shop.auth, 401)):
        c = shop.client
        assert c.get(f"{shop.url}/bookings", params=day, headers=headers).status_code == status
        assert c.post(f"{shop.url}/staff", json={"name": "x"}, headers=headers).status_code == status
        assert c.put(f"{shop.url}/opening-hours", json=[], headers=headers).status_code == status
    assert len(shop.free()) == 6


def test_business_sees_only_its_own_bookings(shop, other_shop):
    booking = shop.book(shop.at(9)).json()
    other_shop.book(other_shop.at(9))
    day = {"day": str(shop.monday)}
    rows = shop.client.get(f"{shop.url}/bookings", params=day, headers=shop.auth).json()
    assert [row["id"] for row in rows] == [booking["id"]]
    assert rows[0]["customer_email"] == "pat@example.com"


def test_one_business_cannot_reach_another(shop, other_shop):
    booking = shop.book(shop.at(9)).json()
    # The right code, but through the wrong business.
    wrong = f"{other_shop.url}/bookings/{booking['id']}"
    assert shop.client.get(wrong, headers=code_of(booking)).status_code == 404
    # Staff of another business.
    assert other_shop.book(other_shop.at(9), staff=shop.staff).status_code == 404


def test_bad_open_times(shop):
    def put(*hours):
        rows = [{"weekday": 1, "opens_at": a, "closes_at": b} for a, b in hours]
        return shop.client.put(f"{shop.url}/opening-hours", json=rows, headers=shop.auth).status_code

    assert put(("12:00", "09:00")) == 422
    assert put(("09:00", "12:00"), ("11:00", "13:00")) == 422
    assert put(("09:00", "12:00"), ("13:00", "17:00")) == 204


def test_answers_and_database_do_not_reveal_secrets(shop, admin):
    booking = shop.book(shop.at(9)).json()
    see = shop.client.get(f"{shop.url}/bookings/{booking['id']}", headers=code_of(booking)).json()
    assert not {"code", "code_hash"} & see.keys()
    saved = str(admin.execute("select * from bookings where id = %s", (booking["id"],)).fetchone())
    assert booking["code"] not in saved


def test_recovers_fast_when_every_connection_is_cut(shop, admin):
    """This is what a database failover looks like to the API."""
    with ThreadPoolExecutor(30) as people:
        list(people.map(lambda _: shop.free(), range(200)))
    count = "select count(*) from pg_stat_activity where usename = 'booking_app'"
    assert admin.execute(count).fetchone()[0] == 10  # The pool is full.

    admin.execute("select pg_terminate_backend(pid) from pg_stat_activity where usename = 'booking_app'")
    started = monotonic()
    with ThreadPoolExecutor(20) as people:
        answers = list(people.map(lambda n: shop.book(shop.at(10), f"p{n}@example.com").status_code, range(20)))
    assert sorted(answers) == [201] + [409] * 19
    assert monotonic() - started < 3


def test_lost_answer_is_not_a_taken_slot(shop, admin, monkeypatch):
    """The booking is saved, but the connection breaks before the API hears so."""
    real, broken = api.pool.connection, []

    @contextmanager
    def breaks_once(timeout=None):
        with real(timeout) as conn:
            yield conn
        if not broken:
            broken.append(True)
            raise psycopg.OperationalError("connection lost")

    monkeypatch.setattr(api.pool, "connection", breaks_once)
    answer = shop.book(shop.at(9))
    assert broken and answer.status_code == 201
    count = admin.execute("select count(*) from bookings where business_id = %s", (shop.id,)).fetchone()[0]
    assert count == 1
    url = f"{shop.url}/bookings/{answer.json()['id']}"
    assert shop.client.get(url, headers=code_of(answer.json())).status_code == 200


def test_database_down_gives_a_clear_answer(shop, monkeypatch):
    @contextmanager
    def always_broken(timeout=None):
        raise psycopg.OperationalError("down")
        yield

    monkeypatch.setattr(api.db, "RETRY_SECONDS", 0.5)
    monkeypatch.setattr(api.pool, "connection", always_broken)
    answer = shop.book(shop.at(9))
    assert answer.status_code == 503 and "Retry-After" in answer.headers


def test_reminder_time_follows_the_booking(shop, admin):
    booking = shop.book(shop.at(9)).json()
    due = lambda: admin.execute("select due_at from reminders where booking_id = %s", (booking["id"],)).fetchone()[0]
    assert due() == shop.at(9).astimezone(timezone.utc) - timedelta(hours=24)
    shop.client.post(f"{shop.url}/bookings/{booking['id']}/move",
                     json={"starts_at": shop.at(10).isoformat()}, headers=code_of(booking))
    assert due() == shop.at(10).astimezone(timezone.utc) - timedelta(hours=24)
