"""A small demo page for the booking platform. It only calls the public API."""

import os
import tempfile
from datetime import datetime, time, timedelta
from zoneinfo import ZoneInfo

import requests
import streamlit as st

# The name in the API's certificate. There is no domain name, so we connect by address.
API_NAME = "booking.internal"
DAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

st.set_page_config(page_title="Booking demo", page_icon="📅")


def setting(name, default=None):
    """Reads a setting from the environment, or from the secrets on Streamlit's website."""
    if name in os.environ:
        return os.environ[name]
    try:
        return st.secrets[name]
    except (KeyError, FileNotFoundError):
        return default


class ByAddress(requests.adapters.HTTPAdapter):
    """Connects to an IP address, but still checks the certificate for our API's name."""

    def init_poolmanager(self, *args, **options):
        super().init_poolmanager(
            *args, server_hostname=API_NAME, assert_hostname=API_NAME, **options
        )


@st.cache_resource
def api_session():
    # The certificate is self-made, so we trust exactly this one and no other.
    with tempfile.NamedTemporaryFile("w", suffix=".crt", delete=False) as file:
        file.write(setting("API_CERTIFICATE"))
    session = requests.Session()
    session.verify = file.name
    session.trust_env = False
    session.mount("https://", ByAddress())
    return session


if not setting("API_ADDRESS") or not setting("API_CERTIFICATE"):
    st.error("The demo is not set up yet. It needs API_ADDRESS and API_CERTIFICATE.")
    st.stop()


def call(method, path, headers=None, **options):
    """Calls the API for the chosen business. Shows an error and returns None if it fails."""
    try:
        answer = api_session().request(
            method, f"https://{setting('API_ADDRESS')}/businesses/{business}{path}",
            headers=headers, timeout=15, **options,
        )
    except requests.RequestException:
        st.error("The booking API cannot be reached right now.")
        return None
    if answer.ok:
        return answer.json() if answer.content else {}
    try:
        detail = answer.json()["detail"]
    except (ValueError, KeyError, TypeError):
        detail = "Something went wrong."
    if not isinstance(detail, str):
        detail = "Please check what you typed."
    st.error(detail)
    return None


def local(text):
    """Turns a time from the API into the business's own time."""
    return datetime.fromisoformat(text).astimezone(zone)


def free_slots(staff_id, day):
    found = call("GET", "/slots", params={"staff_id": staff_id, "day": str(day)})
    return found["free"] if found else []


def pick_slot(staff_id, key):
    """Lets the user pick a day and a free slot. Returns the slot, or None."""
    day = st.date_input("Day", value=today + timedelta(days=1), min_value=today, key=f"{key}_day")
    slots = free_slots(staff_id, day)
    if not slots:
        st.info("No free slots on this day. Please try another day.")
        return None
    return st.selectbox("Free slots", slots, format_func=lambda s: f"{local(s):%H:%M}", key=f"{key}_slot")


st.title("📅 Booking demo")
st.caption("Runs on Oracle Kubernetes Engine. Please use made-up names and emails only.")

business = st.sidebar.text_input("Business ID", value=setting("BUSINESS_ID", "")).strip()
if not business:
    st.info("Enter a business ID on the left. Make one with scripts/create-business.sh.")
    st.stop()

info = call("GET", "/opening-hours")
staff = call("GET", "/staff") if info else None
if info is None or staff is None:
    st.stop()

zone = ZoneInfo(info["timezone"])
today = datetime.now(zone).date()
names = {person["id"]: person["name"] for person in staff}

st.sidebar.write(f"**Time zone:** {info['timezone']}")
st.sidebar.write(f"**Slot length:** {info['slot_minutes']} minutes")
st.sidebar.write("**Open times**")
for row in info["hours"]:
    st.sidebar.write(f"{DAYS[row['weekday'] - 1]}: {row['opens_at'][:5]} to {row['closes_at'][:5]}")
if not info["hours"]:
    st.sidebar.write("Not set yet")

book_tab, change_tab, business_tab = st.tabs(["Book a visit", "My booking", "For the business"])

with book_tab:
    if not names:
        st.info("This business has no staff yet. Add someone under “For the business”.")
    else:
        person = st.selectbox("Who would you like to see?", names, format_func=names.get)
        slot = pick_slot(person, "book")
        name = st.text_input("Your name", max_chars=100)
        email = st.text_input("Your email", max_chars=254)
        if st.button("Book", type="primary", disabled=slot is None):
            if not name or not email:
                st.warning("Please fill in your name and email.")
            else:
                booking = call("POST", "/bookings", json={
                    "staff_id": person, "starts_at": slot, "name": name, "email": email,
                })
                if booking:
                    st.success(f"Booked for {local(booking['starts_at']):%A %d %B at %H:%M}.")
                    st.write("Save these two values. The code is shown only once.")
                    st.code(f"Booking ID: {booking['id']}\nCode:       {booking['code']}", language=None)

with change_tab:
    booking_id = st.text_input("Booking ID").strip()
    code = st.text_input("Code", type="password").strip()
    if booking_id and code:
        path, secret = f"/bookings/{booking_id}", {"X-Booking-Code": code}
        booking = call("GET", path, headers=secret)
        if booking:
            person = names.get(booking["staff_id"], "staff")
            st.write(f"**{local(booking['starts_at']):%A %d %B at %H:%M}** with {person}. "
                     f"Status: **{booking['status']}**")
            if booking["status"] == "booked":
                new_slot = pick_slot(booking["staff_id"], "move")
                move, cancel = st.columns(2)
                if move.button("Move to this slot", disabled=new_slot is None):
                    if call("POST", f"{path}/move", headers=secret, json={"starts_at": new_slot}):
                        st.rerun()
                if cancel.button("Cancel booking"):
                    if call("POST", f"{path}/cancel", headers=secret):
                        st.rerun()

with business_tab:
    key = st.text_input("Business key", type="password").strip()
    if key:
        secret = {"X-Business-Key": key}
        day = st.date_input("Show bookings for", value=today, key="list_day")
        rows = call("GET", "/bookings", headers=secret, params={"day": str(day)})
        if rows is not None:
            if rows:
                st.dataframe([{
                    "Time": f"{local(row['starts_at']):%H:%M}",
                    "Staff": names.get(row["staff_id"], ""),
                    "Customer": row["customer_name"],
                    "Email": row["customer_email"],
                    "Status": row["status"],
                } for row in rows], hide_index=True)
            else:
                st.write("No bookings on this day.")

            with st.form("staff", clear_on_submit=True):
                st.subheader("Add staff")
                new_name = st.text_input("Name", max_chars=100)
                if st.form_submit_button("Add") and new_name:
                    if call("POST", "/staff", headers=secret, json={"name": new_name}):
                        st.rerun()

            with st.form("hours"):
                st.subheader("Set open times")
                st.caption("This replaces all open times. Existing bookings stay as they are.")
                days = st.multiselect("Open on", DAYS, default=DAYS[:5])
                opens = st.time_input("Opens at", time(9))
                closes = st.time_input("Closes at", time(17))
                if st.form_submit_button("Save"):
                    hours = [{"weekday": DAYS.index(d) + 1, "opens_at": str(opens), "closes_at": str(closes)}
                             for d in days]
                    if call("PUT", "/opening-hours", headers=secret, json=hours) is not None:
                        st.rerun()
