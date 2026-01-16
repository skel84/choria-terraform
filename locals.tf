locals {
  server_map = zipmap(var.server_names, var.server_private_ips)

  mgmt = {
    name       = "choria-mgmt"
    private_ip = var.mgmt_private_ip
  }

  host_entries = join("\n", concat(
    [
      "${local.mgmt.private_ip} broker.choria.local aaa.choria.local provisioner.choria.local plugins.choria.local ${local.mgmt.name} ${local.mgmt.name}.choria.local",
    ],
    [for name, ip in local.server_map : "${ip} ${name} ${name}.choria.local"]
  ))

  generated_dir = "${path.module}/generated/credentials"

  issuer_public        = trimspace(file("${local.generated_dir}/issuer/issuer.public"))
  plugin_signer_public = trimspace(file("${local.generated_dir}/client/plugin-signer.public"))

  broker_conf      = templatefile("${path.module}/templates/broker.conf.tftpl", { issuer_public = local.issuer_public })
  provisioner_yaml = templatefile("${path.module}/templates/provisioner.yaml.tftpl", { issuer_public = local.issuer_public })
  helper_rb = templatefile("${path.module}/templates/helper.rb.tftpl", {
    issuer_public        = local.issuer_public
    plugin_signer_public = local.plugin_signer_public
  })

  quadlet_broker = templatefile("${path.module}/templates/quadlet-broker.container.tftpl", {
    mgmt_private_ip = local.mgmt.private_ip
    choria_image    = var.choria_image
  })

  quadlet_aaa = templatefile("${path.module}/templates/quadlet-aaa.container.tftpl", {
    mgmt_private_ip = local.mgmt.private_ip
    aaa_image       = var.aaa_image
  })

  quadlet_provisioner = templatefile("${path.module}/templates/quadlet-provisioner.container.tftpl", {
    mgmt_private_ip    = local.mgmt.private_ip
    provisioner_image  = var.provisioner_image
  })

  quadlet_server = templatefile("${path.module}/templates/quadlet-server.container.tftpl", {
    mgmt_private_ip = local.mgmt.private_ip
    choria_image    = var.choria_image
  })

  quadlet_client = templatefile("${path.module}/templates/quadlet-client.container.tftpl", {
    choria_image = var.choria_image
  })

  mgmt_login_script_b64  = filebase64("${path.module}/templates/choria-mgmt-login.sh.tftpl")
  mgmt_login_service_b64 = filebase64("${path.module}/templates/choria-mgmt-login.service")

  helper_go_b64       = filebase64("${path.module}/tools/choria-login-helper.go")
  helper_makefile_b64 = filebase64("${path.module}/tools/Makefile")

  bootstrap_mgmt = templatefile("${path.module}/templates/bootstrap-mgmt.sh.tftpl", {
    host_entries = local.host_entries
  })

  bootstrap_server = templatefile("${path.module}/templates/bootstrap-server.sh.tftpl", {
    host_entries = local.host_entries
  })

  mgmt_user_data = templatefile("${path.module}/templates/cloud-init-mgmt.yaml.tftpl", {
    hostname                     = local.mgmt.name
    fqdn                         = "${local.mgmt.name}.choria.local"
    broker_conf_b64              = base64encode(local.broker_conf)
    broker_seed_b64              = filebase64("${local.generated_dir}/broker/broker.seed")
    broker_jwt_b64               = filebase64("${local.generated_dir}/broker/broker.jwt")
    broker_private_key_b64       = filebase64("${local.generated_dir}/broker/private.key")
    broker_public_crt_b64        = filebase64("${local.generated_dir}/broker/public.crt")
    issuer_seed_b64              = filebase64("${local.generated_dir}/issuer/issuer.seed")
    issuer_public_b64            = filebase64("${local.generated_dir}/issuer/issuer.public")
    plugin_signer_seed_b64       = filebase64("${local.generated_dir}/client/plugin-signer.seed")
    plugin_signer_public_b64     = filebase64("${local.generated_dir}/client/plugin-signer.public")
    provisioning_jwt_b64         = filebase64("${local.generated_dir}/server/provisioning.jwt")
    aaa_conf_b64                 = filebase64("${path.module}/templates/aaa.conf")
    aaa_choria_conf_b64          = filebase64("${path.module}/templates/aaa-choria.conf")
    aaa_admin_rego_b64           = filebase64("${path.module}/templates/admin.rego")
    aaa_choria_rego_b64          = filebase64("${path.module}/templates/choria.rego")
    aaa_chain_seed_b64           = filebase64("${local.generated_dir}/aaasvc/chain-signer.seed")
    aaa_chain_public_b64         = filebase64("${local.generated_dir}/aaasvc/chain-signer.public")
    aaa_chain_jwt_b64            = filebase64("${local.generated_dir}/aaasvc/chain-signer.jwt")
    aaa_request_seed_b64         = filebase64("${local.generated_dir}/aaasvc/request-signer.seed")
    aaa_request_jwt_b64          = filebase64("${local.generated_dir}/aaasvc/request-signer.jwt")
    aaa_signer_seed_b64          = filebase64("${local.generated_dir}/aaasvc/signer-service.seed")
    aaa_signer_jwt_b64           = filebase64("${local.generated_dir}/aaasvc/signer-service.jwt")
    aaa_private_key_b64          = filebase64("${local.generated_dir}/aaasvc/private.key")
    aaa_public_crt_b64           = filebase64("${local.generated_dir}/aaasvc/public.crt")
    provisioner_yaml_b64         = base64encode(local.provisioner_yaml)
    provisioner_choria_cfg_b64   = filebase64("${path.module}/templates/choria.cfg")
    provisioner_helper_b64       = base64encode(local.helper_rb)
    provisioner_signer_seed_b64  = filebase64("${local.generated_dir}/provisioner/signer.seed")
    provisioner_signer_jwt_b64   = filebase64("${local.generated_dir}/provisioner/signer.jwt")
    quadlet_broker_b64           = base64encode(local.quadlet_broker)
    quadlet_aaa_b64              = base64encode(local.quadlet_aaa)
    quadlet_provisioner_b64      = base64encode(local.quadlet_provisioner)
    quadlet_client_b64           = base64encode(local.quadlet_client)
    helper_go_b64                = local.helper_go_b64
    helper_makefile_b64          = local.helper_makefile_b64
    mgmt_login_script_b64        = local.mgmt_login_script_b64
    mgmt_login_service_b64       = local.mgmt_login_service_b64
    bootstrap_b64                = base64encode(local.bootstrap_mgmt)
  })

  server_user_data = {
    for name, ip in local.server_map : name => templatefile("${path.module}/templates/cloud-init-server.yaml.tftpl", {
      hostname             = name
      fqdn                 = "${name}.choria.local"
      provisioning_jwt_b64 = filebase64("${local.generated_dir}/server/provisioning.jwt")
      quadlet_server_b64   = base64encode(local.quadlet_server)
      bootstrap_b64        = base64encode(local.bootstrap_server)
    })
  }
}
