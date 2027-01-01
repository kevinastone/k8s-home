resource "radarr_root_folder" "movies" {
  path = var.movies_root_folder_path
}

resource "radarr_tag" "mobile" {
  label = "mobile"
}

resource "radarr_download_client_config" "config" {
  check_for_finished_download_interval = 1
  enable_completed_download_handling   = true
  auto_redownload_failed               = true
}

resource "radarr_download_client_sabnzbd" "sabnzbd" {
  enable                     = true
  priority                   = 1
  name                       = "SABnzbd"
  host                       = var.sabnzbd_host
  port                       = var.sabnzbd_port
  api_key                    = var.sabnzbd_api_key
  movie_category             = var.sabnzbd_movie_category
  remove_completed_downloads = true
}

resource "radarr_download_client_qbittorrent" "qbittorrent" {
  enable                     = false
  priority                   = 1
  name                       = "qBittorrent"
  host                       = var.qbittorrent_host
  port                       = var.qbittorrent_port
  remove_completed_downloads = true
}

resource "radarr_root_folder" "movies_mobile" {
  provider = radarr.mobile
  path     = var.mobile_root_folder_path
}

resource "radarr_download_client_config" "mobile" {
  provider                             = radarr.mobile
  check_for_finished_download_interval = 1
  enable_completed_download_handling   = true
  auto_redownload_failed               = true
}

resource "radarr_download_client_sabnzbd" "mobile_sabnzbd" {
  provider                   = radarr.mobile
  enable                     = true
  priority                   = 1
  name                       = "SABnzbd"
  host                       = var.sabnzbd_host
  port                       = var.sabnzbd_port
  api_key                    = var.sabnzbd_api_key
  movie_category             = var.sabnzbd_movie_mobile_category
  remove_completed_downloads = true
}

data "radarr_quality_profile" "mobile" {
  provider = radarr.mobile
  name     = var.mobile_quality_profile_name
}

resource "radarr_import_list_config" "mobile" {
  provider   = radarr.mobile
  sync_level = "removeAndDelete"
}

resource "radarr_import_list_radarr" "mobile" {
  provider             = radarr.mobile
  name                 = "Radarr (mobile)"
  enabled              = true
  enable_auto          = true
  search_on_add        = true
  root_folder_path     = radarr_root_folder.movies_mobile.path
  monitor              = "movieOnly"
  minimum_availability = "released"
  quality_profile_id   = data.radarr_quality_profile.mobile.id
  base_url             = var.radarr_url
  api_key              = var.api_key
  tag_ids              = [radarr_tag.mobile.id]
}


