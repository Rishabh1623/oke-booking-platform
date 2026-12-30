"""Database access for the API and the worker.

The address, user and password come from the standard PG* environment variables.
"""

import logging
import threading
import time

import psycopg
from psycopg_pool import ConnectionPool

log = logging.getLogger("booking.db")

RETRY_SECONDS = 10

# Problems that go away when the second database copy takes over.
RETRY_ERRORS = (psycopg.OperationalError, psycopg.errors.ReadOnlySqlTransaction)


class DatabaseUnavailable(Exception):
    pass


_drain_lock = threading.Lock()
_last_drain: dict[int, float] = {}


def _replace_connections(pool: ConnectionPool) -> None:
    """Throws away every open connection and makes new ones.

    After a failover they are all dead. Finding that out one by one takes too long.
    Many requests notice at the same moment, so this runs at most once a second.
    """
    with _drain_lock:
        now = time.monotonic()
        if now - _last_drain.get(id(pool), -1) < 1:
            return
        _last_drain[id(pool)] = now
    pool.drain()


def make_pool(max_size: int) -> ConnectionPool:
    return ConnectionPool(
        kwargs={
            "connect_timeout": 3,
            "tcp_user_timeout": 5000,  # Notices a dead server within 5 seconds.
            "options": "-c statement_timeout=5000 -c timezone=UTC",
        },
        min_size=1,
        max_size=max_size,
        reconnect_timeout=10,
        open=False,
    )


def run(pool: ConnectionPool, business_id, work):
    """Runs work(conn) in one transaction, limited to one business.

    Tries again for a few seconds if the database is switching over. The work can
    therefore run more than once, so it must be safe to repeat.
    """
    deadline = time.monotonic() + RETRY_SECONDS
    while True:
        conn = None
        try:
            left = max(1.0, deadline - time.monotonic())
            with pool.connection(timeout=left) as conn:
                # Row-level security uses this. It ends with the transaction.
                conn.execute(
                    "select set_config('app.business_id', %s, true)",
                    (str(business_id) if business_id else "",),
                )
                return work(conn)
        except RETRY_ERRORS as error:
            if time.monotonic() >= deadline:
                raise DatabaseUnavailable from error
            if isinstance(error, psycopg.errors.ReadOnlySqlTransaction) or (conn and conn.broken):
                _replace_connections(pool)
            log.warning("database problem, trying again: %s", type(error).__name__)
            time.sleep(0.3)
