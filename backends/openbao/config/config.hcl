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

  request "policy_openbao_admin" {
    operation = "update"
    path      = "sys/policies/acl/openbao-admin"
    data = {
      policy = <<-EOP
        path "*" {
          capabilities = ["create", "read", "update", "delete", "list", "sudo"]
        }
      EOP
    }
  }

  request "role_openbao_admin" {
    operation = "update"
    path      = "auth/kubernetes/role/openbao-admin"
    data = {
      bound_service_account_names      = ["tf-runner"]
      bound_service_account_namespaces = ["openbao"]
      token_policies                   = ["openbao-admin"]
      token_ttl                        = "15m"
    }
  }
}
