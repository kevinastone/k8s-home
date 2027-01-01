variable "radarr_url" {
  type        = string
  description = "Radarr API URL"
  default     = "http://radarr:7878"
}

variable "api_key" {
  type        = string
  description = "Radarr API key"
  sensitive   = true
}

variable "movies_root_folder_path" {
  type        = string
  description = "Radarr movies root folder path"
  default     = "/storage/media/movies"
}

variable "sabnzbd_host" {
  type        = string
  description = "SABnzbd hostname or service name"
  default     = "sabnzbd"
}

variable "sabnzbd_port" {
  type        = number
  description = "SABnzbd port"
  default     = 8080
}

variable "sabnzbd_api_key" {
  type        = string
  description = "SABnzbd API key"
  sensitive   = true
}

variable "sabnzbd_movie_category" {
  type        = string
  description = "SABnzbd category for movies"
  default     = "movies"
}

variable "qbittorrent_host" {
  type        = string
  description = "qBittorrent hostname or service name"
  default     = "qbittorrent"
}

variable "qbittorrent_port" {
  type        = number
  description = "qBittorrent port"
  default     = 8080
}

variable "mobile_radarr_url" {
  type        = string
  description = "Radarr Mobile API URL"
  default     = "http://radarr-mobile:7878"
}

variable "radarr_mobile_api_key" {
  type        = string
  description = "Radarr Mobile API key"
  sensitive   = true
}

variable "mobile_root_folder_path" {
  type        = string
  description = "Radarr Mobile root folder path"
  default     = "/storage/media/movies-mobile"
}

variable "mobile_quality_profile_name" {
  type        = string
  description = "Quality profile name synced by Recyclarr for Radarr Mobile"
  default     = "Mobile (x265)"
}

variable "sabnzbd_movie_mobile_category" {
  type        = string
  description = "SABnzbd category for Movies Mobile"
  default     = "movies-mobile"
}
