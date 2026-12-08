#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Check the security posture of rendered chart manifests.

Usage: helm template ... | check-security.py <chart-name>

Every workload must declare CPU and memory requests and limits, use a
read-only root filesystem, forbid privilege escalation, drop all capabilities
and use a RuntimeDefault or Localhost seccomp profile. Workloads other than the
sensor must run as non-root and must not share host namespaces. The sensor may
only add BPF, PERFMON and SYS_RESOURCE (eBPF) and SETUID, SETGID and CHOWN
(to switch to the nonroot user, after which it holds no capability), and may
only share the host PID namespace.
"""
import sys

import yaml

SENSOR_CAPS = {"BPF", "PERFMON", "SYS_RESOURCE", "SETUID", "SETGID", "CHOWN"}
SENSOR_HOST_PATHS = {
    "/sys/kernel/tracing",
    "/sys/kernel/btf",
    "/var/lib/undenia-sensor",
    "/run/undenia",
}


def pod_specs(docs):
    for d in docs:
        if not isinstance(d, dict):
            continue
        kind = d.get("kind")
        name = f"{kind}/{d.get('metadata', {}).get('name')}"
        if kind in ("Deployment", "DaemonSet", "StatefulSet", "Job"):
            yield name, d["spec"]["template"]["spec"]
        elif kind == "Pod":
            yield name, d["spec"]


def check(chart: str, docs) -> list[str]:
    errors = []
    sensor = chart == "undenia-sensor"
    found = False
    for name, spec in pod_specs(docs):
        found = True
        psc = spec.get("securityContext") or {}
        if not sensor:
            for key in ("hostPID", "hostNetwork", "hostIPC"):
                if spec.get(key):
                    errors.append(f"{name}: {key} is not allowed")
        else:
            if spec.get("hostNetwork") or spec.get("hostIPC"):
                errors.append(f"{name}: the sensor may only share the host PID namespace")
            for v in spec.get("volumes") or []:
                hp = (v.get("hostPath") or {}).get("path")
                if hp and hp not in SENSOR_HOST_PATHS:
                    errors.append(f"{name}: unexpected hostPath {hp}")
        for c in (spec.get("initContainers") or []) + spec["containers"]:
            cname = f"{name}/{c['name']}"
            sc = c.get("securityContext") or {}
            res = c.get("resources") or {}
            for kind in ("requests", "limits"):
                for r in ("cpu", "memory"):
                    if r not in (res.get(kind) or {}):
                        errors.append(f"{cname}: missing resources.{kind}.{r}")
            if sc.get("privileged"):
                errors.append(f"{cname}: privileged container")
            if sc.get("allowPrivilegeEscalation", True):
                errors.append(f"{cname}: allowPrivilegeEscalation must be false")
            if not sc.get("readOnlyRootFilesystem"):
                errors.append(f"{cname}: readOnlyRootFilesystem must be true")
            caps = sc.get("capabilities") or {}
            if "ALL" not in (caps.get("drop") or []):
                errors.append(f"{cname}: capabilities must drop ALL")
            added = set(caps.get("add") or [])
            allowed = SENSOR_CAPS if sensor else set()
            if not added <= allowed:
                errors.append(f"{cname}: capabilities {sorted(added - allowed)} not allowed")
            seccomp = (sc.get("seccompProfile") or psc.get("seccompProfile") or {}).get("type")
            if seccomp not in ("RuntimeDefault", "Localhost"):
                errors.append(f"{cname}: seccompProfile must be RuntimeDefault or Localhost")
            if not sensor:
                non_root = sc.get("runAsNonRoot", psc.get("runAsNonRoot"))
                uid = sc.get("runAsUser", psc.get("runAsUser"))
                if non_root is not True or uid == 0:
                    errors.append(f"{cname}: must run as non-root")
    if not found:
        errors.append("no workload rendered")
    return errors


def main() -> int:
    chart = sys.argv[1]
    docs = list(yaml.safe_load_all(sys.stdin))
    errors = check(chart, docs)
    for e in errors:
        print(f"::error::{chart}: {e}")
    if not errors:
        print(f"{chart}: security checks passed")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
