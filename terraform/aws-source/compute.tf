data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

data "aws_ssm_parameter" "windows" {
  name = "/aws/service/ami-windows-latest/Windows_Server-2022-English-Full-Base"
}

# One role per VM. Administration is through Session Manager, so no SSH or RDP port is open.
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "vm" {
  for_each = toset(["web", "app"])

  name               = "src-vm-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

resource "aws_iam_role_policy_attachment" "ssm" {
  for_each = aws_iam_role.vm

  role       = each.value.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "vm" {
  for_each = aws_iam_role.vm

  name = each.value.name
  role = each.value.name
}

data "aws_iam_policy_document" "db_setup" {
  statement {
    sid       = "ReadAdminLogin"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_db_instance.orders.master_user_secret[0].secret_arn]
  }

  statement {
    sid       = "StoreAppLogin"
    actions   = ["secretsmanager:PutSecretValue"]
    resources = [aws_secretsmanager_secret.app.arn]
  }
}

resource "aws_iam_role_policy" "db_setup" {
  count = var.allow_db_setup ? 1 : 0

  name   = "first-time-db-setup"
  role   = aws_iam_role.vm["app"].id
  policy = data.aws_iam_policy_document.db_setup.json
}

resource "aws_instance" "web" {
  ami                         = data.aws_ssm_parameter.ubuntu.value
  instance_type               = var.web_instance_type
  subnet_id                   = aws_subnet.vm["web"].id
  vpc_security_group_ids      = [aws_security_group.tier["web"].id]
  iam_instance_profile        = aws_iam_instance_profile.vm["web"].name
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/../../app/web/setup.sh.tftpl", {
    index_b64     = filebase64("${path.module}/../../app/web/index.html")
    internal_zone = var.internal_zone
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = 10
    volume_type = "gp3"
    encrypted   = true
  }

  # Migrate to Virtual Machines lists the VMs that carry this tag.
  tags = { Name = "src-web", migrate = "true" }

  # AWS publishes new images often. Do not rebuild the VM because of that.
  lifecycle {
    ignore_changes = [ami]
  }

  depends_on = [aws_route_table_association.vm]
}

resource "aws_instance" "app" {
  ami                         = data.aws_ssm_parameter.windows.value
  instance_type               = var.app_instance_type
  subnet_id                   = aws_subnet.vm["app"].id
  vpc_security_group_ids      = [aws_security_group.tier["app"].id]
  iam_instance_profile        = aws_iam_instance_profile.vm["app"].name
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/../../app/api/setup.ps1.tftpl", {
    region            = var.region
    internal_zone     = var.internal_zone
    db_name           = aws_db_instance.orders.db_name
    app_user          = "shopapp"
    master_secret_arn = aws_db_instance.orders.master_user_secret[0].secret_arn
    app_secret_arn    = aws_secretsmanager_secret.app.arn
    odbc_url          = var.odbc_url
    odbc_sha256       = var.odbc_sha256
    schema_gz         = base64gzip(file("${path.module}/../../app/db/schema.sql"))
    api_gz            = base64gzip(file("${path.module}/../../app/api/api.ashx"))
  })
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
    encrypted   = true
  }

  tags = { Name = "src-app", migrate = "true" }

  lifecycle {
    ignore_changes = [ami]
  }

  # The setup script needs its permissions, a route out and the database name.
  depends_on = [
    aws_iam_role_policy.db_setup,
    aws_iam_role_policy_attachment.ssm,
    aws_route_table_association.vm,
    aws_route53_record.db,
  ]
}
