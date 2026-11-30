// @ts-nocheck
export function validate(instance) {
  const e = [];
  if (instance === null || typeof instance !== "object" || Array.isArray(instance)) {
    e.push({instancePath: "", schemaPath: "" + "/properties"});
  } else {
    if (!("created_at" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/created_at"});
    else {
      if (typeof instance["created_at"] !== "string") e.push({instancePath: "" + "/created_at", schemaPath: "" + "/properties/created_at" + "/type"});
    }
    if (!("deleted" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/deleted"});
    else {
      if (typeof instance["deleted"] !== "number" || !Number.isInteger(instance["deleted"]) || instance["deleted"] < 0 || instance["deleted"] > 255) e.push({instancePath: "" + "/deleted", schemaPath: "" + "/properties/deleted" + "/type"});
    }
    if (!("id" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/id"});
    else {
      if (typeof instance["id"] !== "number" || !Number.isInteger(instance["id"]) || instance["id"] < 0 || instance["id"] > 4294967295) e.push({instancePath: "" + "/id", schemaPath: "" + "/properties/id" + "/type"});
    }
    if (!("md_content" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/md_content"});
    else {
      if (typeof instance["md_content"] !== "string") e.push({instancePath: "" + "/md_content", schemaPath: "" + "/properties/md_content" + "/type"});
    }
    if (!("session_id" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/session_id"});
    else {
      if (typeof instance["session_id"] !== "string") e.push({instancePath: "" + "/session_id", schemaPath: "" + "/properties/session_id" + "/type"});
    }
    if (!("status" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/status"});
    else {
      if (typeof instance["status"] !== "string" || !["pending","in_progress","completed","cancelled","superseded"].includes(instance["status"])) e.push({instancePath: "" + "/status", schemaPath: "" + "/properties/status" + "/enum"});
    }
    if (!("todo" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/todo"});
    else {
      if (typeof instance["todo"] !== "string") e.push({instancePath: "" + "/todo", schemaPath: "" + "/properties/todo" + "/type"});
    }
    if (!("type" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/type"});
    else {
      if (typeof instance["type"] !== "string" || !["unknown","task","bug","feature","chore","milestone"].includes(instance["type"])) e.push({instancePath: "" + "/type", schemaPath: "" + "/properties/type" + "/enum"});
    }
    if (!("updated_at" in instance)) e.push({instancePath: "", schemaPath: "" + "/properties/updated_at"});
    else {
      if (typeof instance["updated_at"] !== "string") e.push({instancePath: "" + "/updated_at", schemaPath: "" + "/properties/updated_at" + "/type"});
    }
    if ("last_actor" in instance) {
      if (typeof instance["last_actor"] !== "string") e.push({instancePath: "" + "/last_actor", schemaPath: "" + "/optionalProperties/last_actor" + "/type"});
    }
    for (const k in instance) {
      if (k !== "created_at" && k !== "deleted" && k !== "id" && k !== "md_content" && k !== "session_id" && k !== "status" && k !== "todo" && k !== "type" && k !== "updated_at" && k !== "last_actor") e.push({instancePath: "" + "/" + k, schemaPath: ""});
    }
  }
  return e;
}
