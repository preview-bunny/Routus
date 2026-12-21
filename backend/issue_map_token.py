"""개발용 토큰 한 건을 발급한다. 원문은 표준 출력 파이프, 등록 정보는 표준 오류로 분리한다."""

import argparse
import hashlib
import json
import re
import secrets
import sys
import time


def issue(developer, now):
    if not re.fullmatch(r"[A-Za-z0-9_-]{1,32}", developer):
        raise ValueError("개발자 별칭은 영문, 숫자, 밑줄, 하이픈 1~32자로 지정하세요.")
    token = secrets.token_urlsafe(32)
    entry = {
        "sha256": hashlib.sha256(token.encode("ascii")).hexdigest(),
        "expiresAt": int(now) + 7 * 86400,
    }
    return token, {developer: entry}


def main():
    parser = argparse.ArgumentParser(description="Routus 개발용 7일 토큰 발급")
    parser.add_argument("developer", help="개발자를 구분하는 별칭")
    args = parser.parse_args()
    if sys.stdout.isatty():
        parser.error("원문은 터미널에 표시하지 않습니다. macOS에서 | pbcopy 를 붙여 실행하세요.")
    try:
        token, registry = issue(args.developer, time.time())
    except ValueError as error:
        parser.error(str(error))
    print(json.dumps(registry, separators=(",", ":")), file=sys.stderr)
    sys.stdout.write(token)


if __name__ == "__main__":
    main()
