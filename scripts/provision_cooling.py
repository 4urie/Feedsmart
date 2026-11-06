"""Prepare local cooling credentials only; never connects to a device or database."""
import argparse
import hashlib
import re
from pathlib import Path
import secrets


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--ca-file', type=Path)
    parser.add_argument('--existing', action='store_true',
                        help='Print digest-only SQL for the existing config without changing it.')
    args = parser.parse_args()
    target = Path(__file__).resolve().parents[1] / 'firmware/FeedSmart_ESP32_1/cooling_config.h'
    if args.existing:
        if args.ca_file:
            parser.error('--existing cannot be combined with --ca-file.')
        if not target.exists():
            parser.error('No existing cooling_config.h; provision with --ca-file first.')
        match = re.search(r'constexpr\s+char\s+COOLING_DEVICE_TOKEN\[\]\s*=\s*"([0-9a-fA-F]{64})"\s*;',
                          target.read_text(encoding='utf-8'))
        if not match:
            parser.error('Existing config must contain a 64-character hexadecimal device token.')
        print_sql(match.group(1))
        return
    if args.ca_file is None:
        parser.error('--ca-file is required when creating a config.')
    ca = args.ca_file.read_text(encoding='utf-8').strip()
    if '-----BEGIN CERTIFICATE-----' not in ca or ')COOLING_CA"' in ca:
        parser.error('Supply a trusted PEM root certificate file.')
    token = secrets.token_hex(32)
    text = ('#pragma once\n'
            '#define COOLING_MOSFET_ONLY 0\n'
            'constexpr bool COOLING_HARDWARE_VERIFIED = false;\n'
            f'constexpr char COOLING_DEVICE_TOKEN[] = "{token}";\n'
            f'constexpr char COOLING_ROOT_CA[] = R"COOLING_CA(\n{ca}\n)COOLING_CA";\n')
    with target.open('x', encoding='utf-8') as handle:
        handle.write(text)
    print(f'Created private config: {target}. Hardware commissioning remains OFF.')
    print_sql(token)


def print_sql(token):
    digest = hashlib.sha256(token.encode()).hexdigest()
    print('Run this digest-only SQL in Supabase SQL Editor:')
    print('update cooling_private.controller set commissioned=false,')
    print(f"token_sha256='{digest}' where device_id='esp32_1';")


if __name__ == '__main__':
    main()
