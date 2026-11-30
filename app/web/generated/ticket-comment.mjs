// @ts-nocheck
export function validate(instance) {
  const e = [];
  if (!Array.isArray(instance)) {
    e.push({instancePath: "", schemaPath: "" + "/elements"});
  } else {
    for (let i = 0; i < instance.length; i++) {
      if (instance[i] === null || typeof instance[i] !== "object" || Array.isArray(instance[i])) {
        e.push({instancePath: "" + "/" + i, schemaPath: "" + "/elements" + "/properties"});
      } else {
        if (!("author_session_id" in instance[i])) e.push({instancePath: "" + "/" + i, schemaPath: "" + "/elements" + "/properties/author_session_id"});
        else {
          if (typeof instance[i]["author_session_id"] !== "string") e.push({instancePath: "" + "/" + i + "/author_session_id", schemaPath: "" + "/elements" + "/properties/author_session_id" + "/type"});
        }
        if (!("content" in instance[i])) e.push({instancePath: "" + "/" + i, schemaPath: "" + "/elements" + "/properties/content"});
        else {
          if (typeof instance[i]["content"] !== "string") e.push({instancePath: "" + "/" + i + "/content", schemaPath: "" + "/elements" + "/properties/content" + "/type"});
        }
        if (!("created_at" in instance[i])) e.push({instancePath: "" + "/" + i, schemaPath: "" + "/elements" + "/properties/created_at"});
        else {
          if (typeof instance[i]["created_at"] !== "string") e.push({instancePath: "" + "/" + i + "/created_at", schemaPath: "" + "/elements" + "/properties/created_at" + "/type"});
        }
        if (!("id" in instance[i])) e.push({instancePath: "" + "/" + i, schemaPath: "" + "/elements" + "/properties/id"});
        else {
          if (typeof instance[i]["id"] !== "number" || !Number.isInteger(instance[i]["id"]) || instance[i]["id"] < 0 || instance[i]["id"] > 4294967295) e.push({instancePath: "" + "/" + i + "/id", schemaPath: "" + "/elements" + "/properties/id" + "/type"});
        }
        if (!("ticket_id" in instance[i])) e.push({instancePath: "" + "/" + i, schemaPath: "" + "/elements" + "/properties/ticket_id"});
        else {
          if (typeof instance[i]["ticket_id"] !== "number" || !Number.isInteger(instance[i]["ticket_id"]) || instance[i]["ticket_id"] < 0 || instance[i]["ticket_id"] > 4294967295) e.push({instancePath: "" + "/" + i + "/ticket_id", schemaPath: "" + "/elements" + "/properties/ticket_id" + "/type"});
        }
        for (const k in instance[i]) {
          if (k !== "author_session_id" && k !== "content" && k !== "created_at" && k !== "id" && k !== "ticket_id") e.push({instancePath: "" + "/" + i + "/" + k, schemaPath: "" + "/elements"});
        }
      }
    }
  }
  return e;
}
