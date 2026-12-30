"""The reminder worker. For now it writes reminders to the log and sends no email."""

import logging
import signal
import threading
from pathlib import Path

from . import db

EVERY_SECONDS = 15
BATCH = 100
ALIVE_FILE = Path("/tmp/alive")

log = logging.getLogger("booking.worker")


def send_due(conn) -> int:
    """Logs due reminders and marks them sent. Returns how many."""
    # The lock lets several workers share the work without sending twice.
    due = conn.execute(
        """select r.id, r.business_id, r.booking_id, b.starts_at
           from reminders r
           join bookings b on b.business_id = r.business_id and b.id = r.booking_id
           where r.sent_at is null and r.due_at <= now()
             and b.status = 'booked' and b.starts_at > now()
           order by r.due_at
           limit %s
           for update of r skip locked""",
        (BATCH,),
    ).fetchall()
    for _, business_id, booking_id, starts_at in due:
        log.info("reminder business=%s booking=%s starts_at=%s",
                 business_id, booking_id, starts_at.isoformat())
    conn.execute(
        "update reminders set sent_at = now() where id = any(%s)", ([row[0] for row in due],)
    )
    return len(due)


def main() -> None:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    signal.signal(signal.SIGINT, lambda *_: stop.set())

    with db.make_pool(max_size=1) as pool:
        log.info("worker started")
        while not stop.is_set():
            ALIVE_FILE.touch()  # Kubernetes restarts the worker if this gets old.
            try:
                more = db.run(pool, None, send_due) == BATCH
            except Exception:
                log.exception("could not send reminders, will try again")
                more = False
            if not more:
                stop.wait(EVERY_SECONDS)
    log.info("worker stopped")


if __name__ == "__main__":
    main()
