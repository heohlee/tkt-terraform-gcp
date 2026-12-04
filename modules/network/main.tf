resource "google_compute_network" "vpc" {
  name = var.network_name

  # Custom subnet mode: a single subnet we control instead of one auto
  # created per region.
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "subnet" {
  name          = var.subnet_name
  region        = var.region
  network       = google_compute_network.vpc.id
  ip_cidr_range = var.subnet_cidr
}

# Only HTTP(S) is open to the internet; it terminates at Caddy on the tagged
# VM. Deliberate public ingress; no other port is reachable this way.
resource "google_compute_firewall" "web" {
  name          = "${var.network_name}-allow-web"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = ["0.0.0.0/0"]
  target_tags   = var.vm_tags

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }
}

# SSH is reachable only through Identity-Aware Proxy's published range
# (gcloud compute ssh ... --tunnel-through-iap).
resource "google_compute_firewall" "ssh_iap" {
  name          = "${var.network_name}-allow-ssh-iap"
  network       = google_compute_network.vpc.id
  direction     = "INGRESS"
  source_ranges = ["35.235.240.0/20"] # Google IAP range
  target_tags   = var.vm_tags

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }
}
