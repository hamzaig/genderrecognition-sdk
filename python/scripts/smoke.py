"""Checks the package against the live API.

    python scripts/smoke.py --auth-only        wrong-key checks only (uses no quota)
    GENDERRECOGNITION_API_KEY=... python scripts/smoke.py [--audio a.wav] [--image p.jpg]

With a key it calls the four name endpoints (4 requests), plus voice age,
gender by voice (v1) and gender by image when files are given.
"""

import argparse
import os
import sys

from genderrecognition import AuthenticationError, GenderRecognition

parser = argparse.ArgumentParser()
parser.add_argument("--auth-only", action="store_true")
parser.add_argument("--audio")
parser.add_argument("--image")
parser.add_argument("--base-url")
args = parser.parse_args()
failures = 0


def check(label, run):
    global failures
    try:
        result = run()
        print(f"ok   {label}" + (f": {result}" if result else ""))
    except Exception as error:  # report every failure and go on
        failures += 1
        print(f"FAIL {label}: {type(error).__name__}: {error}")


def expect_auth_error(call):
    try:
        call()
    except AuthenticationError as error:
        return f"{error.status} {error.message}"
    raise AssertionError("expected AuthenticationError")


wrong = GenderRecognition("sdk-smoke-test-invalid-key", base_url=args.base_url, max_retries=0)
check("wrong key, name endpoint", lambda: expect_auth_error(lambda: wrong.gender_by_name("Alex", "Morgan")))
check("wrong key, upload endpoint", lambda: expect_auth_error(lambda: wrong.voice_age(b"RIFF\0\0\0\0WAVE")))

if not args.auth_only:
    if not os.environ.get("GENDERRECOGNITION_API_KEY"):
        print("Set GENDERRECOGNITION_API_KEY to run the calls that use quota, or pass --auth-only.")
        sys.exit(1 if failures else 0)
    gvr = GenderRecognition(base_url=args.base_url)

    def gender():
        r = gvr.gender_by_name("Alex", "Morgan")
        return f"{r['gender']} {r['confidence']}, {r.get('remainingRequests')} left"

    check("gender_by_name", gender)
    check("age_by_name", lambda: "{age} ({confidence})".format(**gvr.age_by_name("Alex", "Morgan")))
    check("ethnicity_by_name", lambda: "{ethnicity} ({confidence})".format(**gvr.ethnicity_by_name("Alex", "Morgan")))
    check("language_by_name", lambda: "{language} ({confidence})".format(**gvr.language_by_name("Alex", "Morgan")))
    if args.audio:
        check("gender_by_voice", lambda: "{gender}".format(**gvr.gender_by_voice(args.audio)))
        check("voice_age", lambda: "{estimated_age_years} years".format(**gvr.voice_age(args.audio)))
    if args.image:
        check("gender_by_image", lambda: f"{len(gvr.gender_by_image(args.image)['detections'])} detection(s)")

sys.exit(1 if failures else 0)
