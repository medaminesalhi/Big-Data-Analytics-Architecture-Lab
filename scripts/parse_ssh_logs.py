
#!/usr/bin/env python3
"""Parse OpenSSH logs into structured JSONL records for HBase."""

import argparse
import ipaddress
import json
import re

from collections import Counter
from pathlib import Path


# ==========================================
# 1. MONTH MAPPING
# ==========================================

MONTHS = {
    month: number
    for number, month in enumerate(
        (
            "Jan", "Feb", "Mar", "Apr",
            "May", "Jun", "Jul", "Aug",
            "Sep", "Oct", "Nov", "Dec"
        ),
        start=1
    )
}


# ==========================================
# 2. REGULAR EXPRESSIONS
# ==========================================

LOG_RE = re.compile(
    r"^(?P<month>[A-Z][a-z]{2})\s+"
    r"(?P<day>\d{1,2})\s+"
    r"(?P<clock>\d{2}:\d{2}:\d{2})\s+"
    r"(?P<host>\S+)\s+"
    r"sshd\[(?P<pid>\d+)\]:\s*"
    r"(?P<message>.*)$"
)

IP_RE = re.compile(
    r"(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])"
)

USER_PATTERNS = [
    re.compile(
        r"\b(?:Accepted|Failed)\s+\S+\s+for\s+"
        r"(?:invalid user\s+)?(.+?)\s+from\s+"
    ),
    re.compile(r"\bInvalid user\s+(.+?)\s+from\s+"),
    re.compile(
        r"\binput_userauth_request:\s+invalid user\s+"
        r"(.+?)\s+\[preauth\]"
    ),
    re.compile(r"\bsession (?:opened|closed) for user\s+(\S+)"),
    re.compile(r"(?:^|\s)user=(\S+)"),
]


# ==========================================
# 3. EXTRACT SOURCE IP
# ==========================================

def get_ip(message):
    for match in IP_RE.finditer(message):
        try:
            return str(ipaddress.ip_address(match.group()))
        except ValueError:
            continue

    return None


# ==========================================
# 4. EXTRACT USERNAME
# ==========================================

def get_user(message):
    for pattern in USER_PATTERNS:
        found = pattern.search(message)

        if found:
            username = found.group(1).strip()

            if username:
                return username

    return None


# ==========================================
# 5. CLASSIFY SSH EVENT
# ==========================================

def get_status(message):
    if message.startswith("Accepted "):
        return "SUCCESS"

    if (
        "message repeated" in message
        and "Failed password" in message
    ):
        return "FAILED_PASSWORD"

    if message.startswith("Failed password"):
        return "FAILED_PASSWORD"

    if message.startswith("Failed "):
        return "FAILED_OTHER"

    if "session opened" in message:
        return "SESSION_OPENED"

    if "session closed" in message:
        return "SESSION_CLOSED"

    if message.startswith("Invalid user"):
        return "INVALID_USER"

    if "Too many authentication failures" in message:
        return "TOO_MANY_FAILURES"

    if "authentication failure" in message:
        return "AUTH_FAILURE"

    if "POSSIBLE BREAK-IN ATTEMPT" in message:
        return "DNS_WARNING"

    if (
        "Connection closed" in message
        or "disconnect" in message.lower()
    ):
        return "DISCONNECT"

    return "OTHER"


# ==========================================
# 6. PARSE THE ENTIRE LOG FILE
# ==========================================

def parse_file(path):
    events = []
    pid_context = {}

    with path.open("r", encoding="utf-8") as stream:
        for line_num, raw in enumerate(stream, start=1):

            raw = raw.rstrip("\r\n")

            if not raw:
                raise ValueError(
                    f"Empty log line at {line_num}"
                )

            match = LOG_RE.fullmatch(raw)

            if not match:
                raise ValueError(
                    f"Unrecognized line {line_num}: {raw[:120]}"
                )

            month = match.group("month")
            day = int(match.group("day"))
            clock = match.group("clock")

            if month not in MONTHS:
                raise ValueError(
                    f"Invalid month at line {line_num}: {month}"
                )

            hour, minute, second = map(
                int, clock.split(":")
            )

            if not (
                1 <= day <= 31
                and hour < 24
                and minute < 60
                and second < 60
            ):
                raise ValueError(
                    f"Invalid timestamp at line {line_num}"
                )

            pid = int(match.group("pid"))
            message = match.group("message")

            ip = get_ip(message)
            user = get_user(message)

            # Remember information associated with each SSH PID
            context = pid_context.setdefault(
                pid,
                {"ip": None, "user": None}
            )

            if ip:
                context["ip"] = ip

            if user:
                context["user"] = user

            # Some logs summarize several repeated failures
            repeated = re.search(
                r"message repeated\s+(\d+)\s+times",
                message
            )

            # Timestamp-based Row Key + unique line number
            row_key = (
                f"{MONTHS[month]:02d}"
                f"{day:02d}"
                f"{clock.replace(':', '')}"
                f"_{line_num:06d}"
            )

            events.append({
                "row_key": row_key,
                "event": {
                    "timestamp": f"{month} {day:02d} {clock}",
                    "hostname": match.group("host"),
                    "pid": pid,
                    "line_number": line_num,
                    "status": get_status(message),
                    "message": raw,
                    "repeat_count": (
                        int(repeated.group(1))
                        if repeated else None
                    ),
                },
                "source": {
                    "ip": ip,
                    "user": user,
                },
            })

    # Second pass: complete missing data using the same PID
    for event in events:
        pid = event["event"]["pid"]
        context = pid_context[pid]

        if event["source"]["ip"] is None:
            event["source"]["ip"] = context["ip"]

        if event["source"]["user"] is None:
            event["source"]["user"] = context["user"]

    return events


# ==========================================
# 7. EXPORT JSONL
# ==========================================

def main():
    parser = argparse.ArgumentParser(
        description="Convert OpenSSH logs to JSONL"
    )

    parser.add_argument(
        "--input",
        type=Path,
        default=Path("data/raw/OpenSSH_2k.log")
    )

    parser.add_argument(
        "--output",
        type=Path,
        default=Path("data/processed/ssh_logs.jsonl")
    )

    args = parser.parse_args()

    events = parse_file(args.input)

    keys = [event["row_key"] for event in events]

    if len(keys) != len(set(keys)):
        raise RuntimeError(
            "Duplicate HBase Row Keys detected"
        )

    args.output.parent.mkdir(
        parents=True,
        exist_ok=True
    )

    with args.output.open("w", encoding="utf-8") as out:
        for event in events:
            out.write(
                json.dumps(event, ensure_ascii=False) + "\n"
            )

    counts = Counter(
        event["event"]["status"] for event in events
    )

    print(f"Input lines: {len(events)}")
    print(f"Output records: {len(events)}")
    print(f"Unique Row Keys: {len(keys)}")

    print("\nStatus counts:")

    for status, count in counts.most_common():
        print(f"  {status}: {count}")

    print(
        "Source IP coverage:",
        sum(bool(e["source"]["ip"]) for e in events),
        "/", len(events)
    )

    print(
        "Username coverage:",
        sum(bool(e["source"]["user"]) for e in events),
        "/", len(events)
    )

    print(f"\nOutput file: {args.output}")


if __name__ == "__main__":
    main()
