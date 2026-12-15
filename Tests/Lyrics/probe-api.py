#!/usr/bin/env python3
"""低频手动接口采样；不保存用户信息、音频地址或完整歌词。"""
import argparse
import hashlib
import json
import re
from datetime import datetime, timezone
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import urlopen


def project(payload):
    result = {k: payload[k] for k in ('code', 'nolyric', 'uncollected') if k in payload}
    for key in ('lrc', 'tlyric', 'romalrc', 'yrc', 'ytlrc', 'yromalrc'):
        node = payload.get(key)
        if not isinstance(node, dict) or not isinstance(node.get('lyric'), str):
            continue
        text = node['lyric']
        stamps = re.findall(r'\[\d+:\d+(?:\.\d+)?\]|\[\d+,\d+\]|\(\d+,\d+,\d+\)', text)
        result[key] = {'version': node.get('version'), 'utf16Length': len(text.encode('utf-16-le')) // 2,
                       'sha256': hashlib.sha256(text.encode()).hexdigest(), 'timingSample': stamps[:6],
                       'text': '<正文和元数据已省略>'}
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--base-url', default='http://127.0.0.1:3000/')
    parser.add_argument('--output', default='docs/api/samples/task-14/responses.json')
    parser.add_argument('--raw-directory', help='可选：只读取已采样的临时原始响应')
    args = parser.parse_args()
    rows = []
    if args.raw_directory:
        for path in sorted(Path(args.raw_directory).glob('*.json')):
            rows.append({'sample': path.stem, 'response': project(json.loads(path.read_text()))})
    else:
        for identifier in ('347230', '1297747', '1824020871', '1974443814', '1859245776', '139774', '0'):
            try:
                with urlopen(args.base_url.rstrip('/') + '/lyric/new?id=' + identifier, timeout=20) as response:
                    rows.append({'songID': identifier, 'httpStatus': response.status,
                                 'response': project(json.load(response))})
            except (HTTPError, URLError, TimeoutError) as error:
                rows.append({'songID': identifier, 'error': type(error).__name__})
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps({'capturedAtUTC': datetime.now(timezone.utc).isoformat(),
                                 'source': args.base_url, 'projectionOnly': True, 'samples': rows},
                                ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
