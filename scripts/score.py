#!/usr/bin/env python3
"""받아쓴 결과를 정답과 견줘 글자 오류율(CER)을 잰다.

  python3 scripts/score.py 정답.txt 결과.tsv

정답.txt  : 한 줄에 한 문장. 앞의 「1. 」 번호는 무시한다.
결과.tsv  : 「파일경로<탭>받아쓴 글」. 파일 이름의 번호(01.wav → 1번째 문장)로 짝을 맞춘다.
띄어쓰기, 문장부호, 대소문자 차이는 틀린 것으로 세지 않는다.
"""
import collections
import os
import re
import sys


def norm(s):
    return re.sub(r"[^0-9a-z가-힣]", "", s.lower())


def distance(a, b):
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        cur = [i]
        for j, y in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[-1] + 1, prev[j - 1] + (x != y)))
        prev = cur
    return prev[-1]


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with open(sys.argv[1], encoding="utf-8") as f:
        answers = [re.sub(r"^\d+\.\s*", "", l.strip()) for l in f if l.strip()]
    groups = collections.OrderedDict()
    with open(sys.argv[2], encoding="utf-8") as f:
        for line in f:
            path, _, text = line.rstrip("\n").partition("\t")
            number = re.match(r"\d+", os.path.basename(path))
            if not number or not 1 <= int(number[0]) <= len(answers):
                print(f"건너뜀(번호를 모름): {path}", file=sys.stderr)
                continue
            answer = answers[int(number[0]) - 1]
            wrong = distance(norm(answer), norm(text))
            key = os.path.basename(os.path.dirname(path)) or "."
            groups.setdefault(key, []).append((number[0], answer, text, wrong, len(norm(answer))))
    print("| 묶음 | 번호 | 받아쓴 글 | 틀린 글자 |\n|---|---|---|---|")
    for key, rows in groups.items():
        for number, _, text, wrong, total in rows:
            print(f"| {key} | {number} | {text or '(빈 결과)'} | {wrong}/{total} |")
    print("\n| 묶음 | 문장 | 글자 오류율 | 완전히 맞은 문장 |\n|---|---|---|---|")
    for key, rows in groups.items():
        wrong, total = sum(r[3] for r in rows), sum(r[4] for r in rows)
        print(f"| {key} | {len(rows)} | {100 * wrong / total:.1f}% | {sum(r[3] == 0 for r in rows)} |")


if __name__ == "__main__":
    main()
