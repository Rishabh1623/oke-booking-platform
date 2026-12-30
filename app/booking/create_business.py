"""Creates a business and prints its key once. Run by scripts/create-business.sh."""

import argparse
from uuid import uuid4
from zoneinfo import available_timezones

from . import db, security


def create(pool, name: str, timezone: str, slot_minutes: int) -> tuple[str, str]:
    business_id, key = uuid4(), security.new_secret()
    db.run(pool, business_id, lambda conn: conn.execute(
        """insert into businesses (id, name, timezone, slot_minutes, key_hash)
           values (%s, %s, %s, %s, %s) on conflict (id) do nothing""",
        (business_id, name, timezone, slot_minutes, security.hash_secret(key)),
    ))
    return str(business_id), key


def main() -> None:
    parser = argparse.ArgumentParser(description="Create a business.")
    parser.add_argument("name")
    parser.add_argument("--timezone", default="UTC", help="for example America/New_York")
    parser.add_argument("--slot-minutes", type=int, default=30)
    args = parser.parse_args()
    if args.timezone not in available_timezones():
        parser.error(f"unknown time zone: {args.timezone}")
    if not 5 <= args.slot_minutes <= 240:
        parser.error("slot minutes must be between 5 and 240")

    with db.make_pool(max_size=1) as pool:
        business_id, key = create(pool, args.name, args.timezone, args.slot_minutes)
    print(f"Business ID:  {business_id}")
    print(f"Business key: {key}")
    print("Save the key now. It cannot be shown again.")


if __name__ == "__main__":
    main()
