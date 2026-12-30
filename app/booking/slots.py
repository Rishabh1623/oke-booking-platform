"""Works out which slots a business offers."""

from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo


def slots_on(
    day: date, hours: list[tuple[int, time, time]], tz: str, slot_minutes: int
) -> list[datetime]:
    """Returns the start of every slot on a local day, in UTC.

    Hours are (weekday, opens_at, closes_at) in the business's own time zone.
    """
    zone = ZoneInfo(tz)
    step = timedelta(minutes=slot_minutes)
    starts = set()
    for weekday, opens_at, closes_at in hours:
        if weekday != day.isoweekday():
            continue
        # Counts in UTC, so days when the clocks change stay correct.
        start = datetime.combine(day, opens_at, zone).astimezone(timezone.utc)
        end = datetime.combine(day, closes_at, zone).astimezone(timezone.utc)
        while start + step <= end:
            starts.add(start)
            start += step
    return sorted(starts)


def is_slot(
    starts_at: datetime, hours: list[tuple[int, time, time]], tz: str, slot_minutes: int
) -> bool:
    day = starts_at.astimezone(ZoneInfo(tz)).date()
    return starts_at in slots_on(day, hours, tz, slot_minutes)
