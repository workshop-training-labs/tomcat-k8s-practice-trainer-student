#!/usr/bin/env bash
# scan.sh <image>: how many known vulnerabilities, by severity (with the databases that are on this VM)
trivy image --quiet --skip-db-update --skip-java-db-update --offline-scan --scanners vuln --format json "$1" \
  | jq -r '[.Results[]?.Vulnerabilities[]?] as $v
           | "total \($v|length): " + (["CRITICAL","HIGH","MEDIUM","LOW"] | map(. as $s | "\($s) \([$v[]|select(.Severity==$s)]|length)") | join(", "))'
