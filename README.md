# Undenia Helm charts

Kubernetes charts for [Undenia](https://github.com/undenia/undenia).

```bash
helm repo add undenia https://undenia.github.io/helm-charts
helm install undenia undenia/sensor -n undenia-system --create-namespace
```

| Chart | Deploys |
| --- | --- |
| [`sensor`](charts/sensor/) | The eBPF sensor as a DaemonSet, one per node |
| [`gateway`](charts/gateway/) | The LLM and MCP gateway as a Deployment |

> Status: skeleton. The charts are not usable yet.

## Contributing

Bump the chart `version` in `Chart.yaml` with every change. Sign off every commit (DCO), as described in the [main contributing guide](https://github.com/undenia/undenia/blob/main/CONTRIBUTING.md).

## License

Apache License 2.0.
