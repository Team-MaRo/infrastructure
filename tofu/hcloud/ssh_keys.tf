# The same key as the user's in cloud-init/node.yaml; a new key goes into both.
resource "hcloud_ssh_key" "d3strukt0r" {
  name       = "D3strukt0r"
  public_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMyo6EpbVTkB97J+PgeHxcB3td2knOowuSXckRanvqBL"
}
