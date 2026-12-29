locals {
  lock = var.lock == null ? null : {
    kind  = var.lock.kind
    name  = coalesce(var.lock.name, "lock-${var.lock.kind}")
    notes = var.lock.kind == "CanNotDelete" ? "Cannot delete the resource or its child resources." : "Cannot delete or modify the resource or its child resources."
  }
}
