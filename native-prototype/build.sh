#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
exec g++ -std=c++20 -O2 -Wall -Wextra -Wpedantic main.cpp -o ttyx-route-scaffold
