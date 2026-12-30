import logging

from booking import worker


def make_due(admin, booking):
    admin.execute("update reminders set due_at = now() where booking_id = %s", (booking["id"],))


def sent(admin, booking):
    return admin.execute("select sent_at from reminders where booking_id = %s", (booking["id"],)).fetchone()[0]


def test_due_reminders_are_logged_once(shop, other_shop, admin, worker_conn, caplog):
    caplog.set_level(logging.INFO)
    due, foreign, later, cancelled = (
        shop.book(shop.at(9)).json(), other_shop.book(other_shop.at(9)).json(),
        shop.book(shop.at(10)).json(), shop.book(shop.at(11)).json(),
    )
    for booking in (due, foreign, cancelled):
        make_due(admin, booking)
    shop.client.post(f"{shop.url}/bookings/{cancelled['id']}/cancel", headers={"X-Booking-Code": cancelled["code"]})

    caplog.clear()
    assert worker.send_due(worker_conn) == 2
    worker_conn.commit()
    assert due["id"] in caplog.text and foreign["id"] in caplog.text
    assert "example.com" not in caplog.text
    assert sent(admin, due) and sent(admin, foreign)
    assert not sent(admin, later) and not sent(admin, cancelled)

    assert worker.send_due(worker_conn) == 0


def test_a_stopped_worker_loses_nothing(shop, admin, worker_conn):
    booking = shop.book(shop.at(9)).json()
    make_due(admin, booking)
    assert worker.send_due(worker_conn) == 1
    worker_conn.rollback()  # Stopped before saving.
    assert worker.send_due(worker_conn) == 1
    worker_conn.commit()
    assert sent(admin, booking)
