# kubectl/flux client configuration for the eu-0001 devbox.
#
# ~/.kube/config was a hand-made copy of the legacy k3s admin kubeconfig whose
# server had been rewritten to https://kubernetes.default.svc:443. On an eu-0001
# worker that name resolves to 10.96.0.1, the eu-0001 apiserver, which is signed
# by the kubeadm CA, not by the k3s CA embedded in the file ("x509: certificate
# signed by unknown authority"). Nothing generated that file: home.nix only
# exported KUBECONFIG=$HOME/.kube/config.
#
# This module renders the file instead. Server and CA are public: the server is
# clusters.eu-0001.api in the infra repo's fleet/clusters.nix and the CA is the
# worker's /etc/kubernetes/pki/ca.crt. The credential is NOT: the user entry
# only points at a client certificate and key under ~/.kube/eu-0001/, which are
# provisioned outside this repo and never enter the Nix store.
#
# Consumer: kubectl, flux and helm on cc-fr-lau-devbox-01 (agents, operators).
# Falsifier: after `hms`, `kubectl get --raw /version` fails with an x509 error,
# or ~/.kube/config contains inline key material.
{
  config,
  lib,
  hostname,
  ...
}: let
  server = "https://api.eu-0001.centralcloud.net:6443";
  caFile = ../../config/kube/eu-0001-ca.crt;
  credDir = "${config.home.homeDirectory}/.kube/eu-0001";
in {
  config = lib.mkIf (hostname == "cc-fr-lau-devbox-01") {
    # force: replaces the stale hand-made file (legacy k3s admin credential).
    home.file.".kube/config" = {
      force = true;
      text = ''
        apiVersion: v1
        kind: Config
        clusters:
          - name: eu-0001
            cluster:
              server: ${server}
              certificate-authority: ${caFile}
        users:
          - name: eu-0001-agent
            user:
              client-certificate: ${credDir}/client.crt
              client-key: ${credDir}/client.key
        contexts:
          - name: eu-0001
            context:
              cluster: eu-0001
              user: eu-0001-agent
        current-context: eu-0001
      '';
    };
  };
}
