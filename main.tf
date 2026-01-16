provider "hcloud" {}

resource "hcloud_ssh_key" "default" {
  name       = var.ssh_key_name
  public_key = file(pathexpand(var.ssh_public_key_path))
}

resource "hcloud_network" "choria" {
  name     = "choria"
  ip_range = var.network_cidr
}

resource "hcloud_network_subnet" "choria" {
  type         = "cloud"
  network_id   = hcloud_network.choria.id
  network_zone = var.network_zone
  ip_range     = var.subnet_cidr
}

resource "hcloud_server" "mgmt" {
  name        = local.mgmt.name
  image       = var.image
  server_type = var.mgmt_server_type
  location    = var.location
  user_data   = local.mgmt_user_data

  ssh_keys = [hcloud_ssh_key.default.id]

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  network {
    network_id = hcloud_network.choria.id
    ip         = local.mgmt.private_ip
  }

  depends_on = [hcloud_network_subnet.choria]

  lifecycle {
    ignore_changes = [user_data]
  }
}

resource "hcloud_server" "servers" {
  for_each    = local.server_map
  name        = each.key
  image       = var.image
  server_type = var.server_type
  location    = var.location
  user_data   = local.server_user_data[each.key]

  ssh_keys = [hcloud_ssh_key.default.id]

  public_net {
    ipv4_enabled = true
    ipv6_enabled = true
  }

  network {
    network_id = hcloud_network.choria.id
    ip         = each.value
  }

  depends_on = [hcloud_network_subnet.choria]

  lifecycle {
    ignore_changes = [user_data]
  }
}
