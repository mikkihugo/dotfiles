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
# worker's /etc/kubernetes/pki/ca.crt.
#
# Identity: the user entry runs an exec credential plugin,
# kube-eu-0001-credential (scripts/kube-eu-0001-credential). It asks OpenBao
# for an 8h client certificate from pki_kube_eu_0001/issue/eu-0001-operator.
# That role pins CN=<user> and O=centralcloud:eu-0001-operators, a group that
# gets read access without Secrets, plus `flux reconcile` and nothing else
# (infra clusters/eu-0001/infrastructure/operator-access). The plugin caches
# the pair in ~/.kube/eu-0001/client.{crt,key} (0600) until 15 min before
# expiry. The credential never enters git or the Nix store, and the plugin
# fails closed when OpenBao is unreachable or the token is missing or expired.
#
# ~/.kube/config is a read-only symlink into the Nix store: `kubectl config
# set-*`/`use-context` fail on this host, and scripts/fetch-kubeconfig (legacy
# rigel k3s) must be given another path (`fetch-kubeconfig ~/.kube/rigel`).
#
# Consumer: kubectl, flux and helm on cc-fr-lau-devbox-01 (agents, operators).
# Falsifier: after `hms` and the infra owner steps, `kubectl auth whoami` does
# not show the group centralcloud:eu-0001-operators, ~/.kube/config contains
# inline key material, or a cached client.key is readable by group/other.
{
  config,
  lib,
  pkgs,
  hostname,
  ...
}: let
  server = "https://api.eu-0001.centralcloud.net:6443";
  caFile = ../../config/kube/eu-0001-ca.crt;
  # Kubernetes username (certificate CN). Must be in the OpenBao role's
  # allowed_domains; the role rejects any other CN.
  kubeUser = config.home.username;
  credential = pkgs.writeShellApplication {
    name = "kube-eu-0001-credential";
    runtimeInputs = with pkgs; [coreutils findutils gnugrep jq openbao openssl util-linux];
    text =
      lib.replaceStrings ["@cn@" "@group@" "@baoAddr@"] [
        kubeUser
        "centralcloud:eu-0001-operators"
        # Same per-host value home.nix exports, so the plugin also works when
        # kubectl runs without the session environment.
        config.home.sessionVariables.BAO_ADDR
      ]
      (builtins.readFile ../../scripts/kube-eu-0001-credential);
  };
in {
  config = lib.mkIf (hostname == "cc-fr-lau-devbox-01") {
    # On PATH for `kube-eu-0001-credential --force` (re-issue now).
    home.packages = [credential];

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
          - name: eu-0001-operator
            user:
              exec:
                apiVersion: client.authentication.k8s.io/v1
                command: ${lib.getExe credential}
                interactiveMode: Never
                provideClusterInfo: false
                installHint: >-
                  kube-eu-0001-credential needs an OpenBao token that may issue
                  from pki_kube_eu_0001/issue/eu-0001-operator
                  (run: bao login -method=oidc)
        contexts:
          - name: eu-0001
            context:
              cluster: eu-0001
              user: eu-0001-operator
        current-context: eu-0001
      '';
    };
  };
}
