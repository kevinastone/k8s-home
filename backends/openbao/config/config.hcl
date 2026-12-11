ui            = true
disable_mlock = true

storage "raft" {
  path = "/openbao/data"

  retry_join {
    leader_api_addr = "http://openbao-0.openbao-headless.openbao.svc.cluster.local:8200"
  }

  retry_join {
    leader_api_addr = "http://openbao-1.openbao-headless.openbao.svc.cluster.local:8200"
  }

  retry_join {
    leader_api_addr = "http://openbao-2.openbao-headless.openbao.svc.cluster.local:8200"
  }
}

listener "tcp" {
  address         = "[::]:8200"
  cluster_address = "[::]:8201"
  tls_disable     = true

  telemetry {
    unauthenticated_metrics_access = true
  }
}

telemetry {
  prometheus_retention_time = "30s"
  disable_hostname          = true
}

seal "static" {
  current_key_id = "20261211-1"
  current_key    = "file:///openbao/unseal/current.key"
}

initialize "bootstrap" {
  request "enable_internal_kv" {
    operation = "update"
    path      = "sys/mounts/internal"
    data = {
      type        = "kv"
      description = "In-cluster internal secrets managed by OpenTofu and ESO"
      options = {
        version = "2"
      }
    }
  }

  request "enable_kubernetes_auth" {
    operation = "update"
    path      = "sys/auth/kubernetes"
    data = {
      type        = "kubernetes"
      description = "Kubernetes ServiceAccount JWT authentication"
    }
  }

  request "configure_kubernetes_auth" {
    operation = "update"
    path      = "auth/kubernetes/config"
    data = {
      kubernetes_host = "https://kubernetes.default.svc:443"
    }
  }

  request "policy_external_secrets" {
    operation = "update"
    path      = "sys/policies/acl/external-secrets"
    data = {
      policy = <<-EOP
        path "internal/data/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }

        path "internal/metadata/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }
      EOP
    }
  }

  request "policy_tf_runner" {
    operation = "update"
    path      = "sys/policies/acl/tf-runner"
    data = {
      policy = <<-EOP
        path "internal/data/rustfs/root" {
          capabilities = ["read"]
        }

        path "internal/metadata/rustfs/root" {
          capabilities = ["read"]
        }

        path "internal/data/s3/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }

        path "internal/metadata/s3/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }

        path "internal/data/media/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }

        path "internal/metadata/media/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }

        path "internal/data/homepage/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }

        path "internal/metadata/homepage/*" {
          capabilities = ["create", "read", "update", "delete", "list"]
        }
      EOP
    }
  }

  request "role_external_secrets" {
    operation = "update"
    path      = "auth/kubernetes/role/external-secrets"
    data = {
      bound_service_account_names      = ["external-secrets"]
      bound_service_account_namespaces = ["external-secrets"]
      token_policies                   = ["external-secrets"]
      token_ttl                        = "1h"
    }
  }

  request "role_tf_runner" {
    operation = "update"
    path      = "auth/kubernetes/role/tf-runner"
    data = {
      bound_service_account_names = ["tf-runner"]
      bound_service_account_namespaces = [
        "clickhouse",
        "dragonfly-operator-system",
        "kanidm",
        "media",
        "postgres",
        "rustfs",
      ]
      token_policies = ["tf-runner"]
      token_ttl      = "15m"
    }
  }
}
