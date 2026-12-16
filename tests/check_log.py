"""Check the recorded +20% boost-on and boost-off smoke test."""

import math
import sys
from pathlib import Path


def verify(lines):
    phase = {}
    passed = set()
    failures = []
    for line in lines:
        _, separator, message = line.partition("[HorsepowerBoost] ")
        if not separator or not message.startswith("event="):
            continue
        fields = dict(field.split("=", 1) for field in message.split())
        event = fields["event"]
        tractor = fields.get("tractor")
        if event in {"rejected", "unavailable"} or fields.get("result") == "FAIL":
            failures.append(message.strip())
            continue
        if event in {"on", "off", "master_off"}:
            expected = 1.2 if event == "on" else 1.0
            if event == "on" and not close(fields["expected"], expected):
                phase.pop(tractor, None)
                continue
            if not (fields["refresh"] == "true" and close(fields["measured"], expected)):
                failures.append(message.strip())
                continue
            if event == "on":
                phase[tractor] = "on"
            elif phase.get(tractor) == "positive_wear":
                phase[tractor] = "off"
        elif event == "percent":
            phase.pop(tractor, None)
        elif event == "wear" and float(fields["seconds"]) >= 9.9:
            eligible = float(fields["eligible"])
            damage = float(fields["extraDamage"])
            if phase.get(tractor) == "on" and fields["active"] == "true":
                if eligible >= 9.9:
                    if not math.isclose(damage, eligible * 0.01 / 60, abs_tol=0.00001):
                        failures.append(message.strip())
                    else:
                        phase[tractor] = "positive_wear"
            elif phase.get(tractor) == "off" and fields["active"] == "false":
                if eligible != 0 or damage != 0:
                    failures.append(message.strip())
                elif fields["engine"] == "true":
                    phase[tractor] = "no_wear"
        elif event == "sample" and phase.get(tractor) == "no_wear":
            if fields.get("result") == "PASS" and close(fields["measured"], 1.0):
                passed.add(tractor)
    return failures, passed


def close(value, expected):
    return math.isclose(float(value), expected, abs_tol=0.001)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tests/check_log.py /path/to/log.txt")
    try:
        with Path(sys.argv[1]).open(encoding="utf-8", errors="replace") as log:
            failures, passed = verify(log)
    except (OSError, KeyError, ValueError) as error:
        raise SystemExit(f"Could not verify log: {error}") from error
    if failures:
        raise SystemExit("FAIL\n" + "\n".join(failures))
    if not passed:
        raise SystemExit("INCOMPLETE: no tractor recorded +20% torque, extra wear, and a return to stock torque with zero extra wear.")
    print("PASS: boost, extra wear, and return to stock torque and zero extra wear on tractor(s) " + ", ".join(sorted(passed)))
