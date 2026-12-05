# Helm

The Password Pusher Helm chart has moved to [apnotic/pwpush-helm](https://github.com/apnotic/pwpush-helm) (`charts/passwordpusher`, chart name `passwordpusher`).

Docs: [Self-hosted Kubernetes](https://docs.pwpush.com/docs/self-hosted-kubernetes/).

## Install

Requires Helm 3+.

```bash
helm repo add pwpush https://apnotic.github.io/pwpush-helm
helm repo update
helm install my-passwordpusher pwpush/passwordpusher
```

Or from OCI:

```bash
helm install my-passwordpusher oci://ghcr.io/apnotic/charts/passwordpusher
```

## Upgrade from this directory

The chart name (`passwordpusher`) and resource names are unchanged. An existing install from `containers/helm` can be upgraded in place:

```bash
helm upgrade my-passwordpusher pwpush/passwordpusher
```
