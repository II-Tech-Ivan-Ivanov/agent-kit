#!/usr/bin/env bash
until npm test; do claude -p "fix the failing test"; done
