from datetime import date, datetime, time, timezone

from booking.slots import is_slot, slots_on

NINE_TO_ELEVEN = [(7, time(9), time(11))]


def test_slots_follow_the_clock_change():
    # New York moved its clocks on Sunday 8 March 2026.
    before = slots_on(date(2026, 3, 1), NINE_TO_ELEVEN, "America/New_York", 60)
    after = slots_on(date(2026, 3, 8), NINE_TO_ELEVEN, "America/New_York", 60)
    assert before == [datetime(2026, 3, 1, h, tzinfo=timezone.utc) for h in (14, 15)]
    assert after == [datetime(2026, 3, 8, h, tzinfo=timezone.utc) for h in (13, 14)]


def test_a_slot_must_end_before_closing():
    assert len(slots_on(date(2026, 3, 1), NINE_TO_ELEVEN, "UTC", 45)) == 2


def test_slot_on_another_utc_day():
    # 09:00 on Sunday in Auckland is still Saturday in UTC.
    start = datetime(2026, 2, 28, 20, tzinfo=timezone.utc)
    assert is_slot(start, NINE_TO_ELEVEN, "Pacific/Auckland", 60)
    assert not is_slot(start, NINE_TO_ELEVEN, "UTC", 60)
