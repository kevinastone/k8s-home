resource "prowlarr_indexer" "nzbgeek" {
  enable          = true
  name            = "NZBGeek"
  implementation  = "Newznab"
  config_contract = "NewznabSettings"
  protocol        = "usenet"
  app_profile_id  = 1
  priority        = 1
  redirect        = true

  fields = [
    {
      name       = "baseUrl"
      text_value = "https://api.nzbgeek.info"
    },
    {
      name       = "apiPath"
      text_value = "/api"
    },
    {
      name            = "apiKey"
      sensitive_value = var.NZBGEEK_API_KEY
    },
    {
      name         = "baseSettings.limitsUnit"
      number_value = 0
    },
    {
      name       = "vipExpiration"
      text_value = ""
    }
  ]
}

resource "prowlarr_indexer" "ninjacentral" {
  enable          = true
  name            = "NinjaCentral"
  implementation  = "Newznab"
  config_contract = "NewznabSettings"
  protocol        = "usenet"
  app_profile_id  = 1
  priority        = 1
  redirect        = true

  fields = [
    {
      name       = "baseUrl"
      text_value = "https://ninjacentral.co.za"
    },
    {
      name       = "apiPath"
      text_value = "/api"
    },
    {
      name            = "apiKey"
      sensitive_value = var.NINJACENTRAL_API_KEY
    },
    {
      name         = "baseSettings.queryLimit"
      number_value = 2000
    },
    {
      name         = "baseSettings.grabLimit"
      number_value = 450
    },
    {
      name         = "baseSettings.limitsUnit"
      number_value = 0
    },
    {
      name       = "vipExpiration"
      text_value = ""
    }
  ]
}

resource "prowlarr_download_client_sabnzbd" "sabnzbd" {
  enable   = true
  priority = 1
  name     = "SABnzbd"
  host     = var.sabnzbd_host
  port     = var.sabnzbd_port
  api_key  = var.sabnzbd_api_key
  category = "*"
}

resource "prowlarr_application_radarr" "radarr" {
  name            = "Radarr"
  sync_level      = "fullSync"
  base_url        = var.radarr_url
  prowlarr_url    = var.prowlarr_url
  api_key         = var.radarr_api_key
  sync_categories = [2000, 2010, 2020, 2030, 2040, 2045, 2050, 2060]
}

resource "prowlarr_application_radarr" "radarr_mobile" {
  name            = "Radarr Mobile"
  sync_level      = "fullSync"
  base_url        = var.radarr_mobile_url
  prowlarr_url    = var.prowlarr_url
  api_key         = var.radarr_mobile_api_key
  sync_categories = [2000, 2010, 2020, 2030, 2040, 2050, 2060]
}

resource "prowlarr_application_sonarr" "sonarr" {
  name            = "Sonarr"
  sync_level      = "fullSync"
  base_url        = var.sonarr_url
  prowlarr_url    = var.prowlarr_url
  api_key         = var.sonarr_api_key
  sync_categories = [5000, 5020, 5030, 5040, 5045]
}

resource "prowlarr_application_sonarr" "sonarr_mobile" {
  name            = "Sonarr Mobile"
  sync_level      = "fullSync"
  base_url        = var.sonarr_mobile_url
  prowlarr_url    = var.prowlarr_url
  api_key         = var.sonarr_mobile_api_key
  sync_categories = [5000, 5020, 5030, 5040]
}


