import os
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo

import psycopg
import pytest
from fastapi.testclient import TestClient

from booking import api, create_business

NEW_YORK = ZoneInfo("America/New_York")


@pytest.fixture(scope="session")
def client():
    with TestClient(api.app) as client:
        yield client


@pytest.fixture
def admin():
    """An admin connection, to look at and change what the app cannot."""
    with psycopg.connect(os.environ["ADMIN_DSN"], autocommit=True) as conn:
        yield conn


@pytest.fixture
def worker_conn():
    with psycopg.connect(user="reminder_worker", password=os.environ["WORKER_PASSWORD"]) as conn:
        yield conn


class Shop:
    """A business that is open Mondays from 09:00 to 12:00, New York time."""

    def __init__(self, client):
        self.client = client
        self.id, self.key = create_business.create(api.pool, "Shop", "America/New_York", 30)
        self.url = f"/businesses/{self.id}"
        self.auth = {"X-Business-Key": self.key}
        self.staff = client.post(f"{self.url}/staff", json={"name": "Sam"}, headers=self.auth).json()["id"]
        hours = [{"weekday": 1, "opens_at": "09:00", "closes_at": "12:00"}]
        assert client.put(f"{self.url}/opening-hours", json=hours, headers=self.auth).status_code == 204
        today = datetime.now(NEW_YORK).date()
        self.monday = today + timedelta(days=7 + (7 - today.weekday()) % 7)

    def at(self, hour, minute=0):
        return datetime(self.monday.year, self.monday.month, self.monday.day, hour, minute, tzinfo=NEW_YORK)

    def book(self, starts_at, email="pat@example.com", staff=None):
        return self.client.post(f"{self.url}/bookings", json={
            "staff_id": staff or self.staff, "starts_at": starts_at.isoformat(),
            "name": "Pat", "email": email,
        })

    def free(self):
        answer = self.client.get(f"{self.url}/slots", params={"staff_id": self.staff, "day": str(self.monday)})
        return [datetime.fromisoformat(slot) for slot in answer.json()["free"]]


@pytest.fixture
def shop(client):
    return Shop(client)


@pytest.fixture
def other_shop(client):
    return Shop(client)
