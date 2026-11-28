# One private namespace. Images are pushed to the endpoint output.

module "container_registry" {
  source = "../.."

  namespaces = {
    app = { description = "Application images" }
  }
}
