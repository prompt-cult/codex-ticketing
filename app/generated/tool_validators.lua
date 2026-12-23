local M = {
   ticket_add = require("app.generated.tool_ticket_add"),
   ticket_get = require("app.generated.tool_ticket_get"),
   ticket_list = require("app.generated.tool_ticket_list"),
   ticket_comment = require("app.generated.tool_ticket_comment"),
   ticket_status = require("app.generated.tool_ticket_status"),
   ticket_adopt = require("app.generated.tool_ticket_adopt"),
   ticket_rules = require("app.generated.tool_empty"),
   ticket_help = require("app.generated.tool_empty"),
   ticket_session_id = require("app.generated.tool_ticket_session_id"),
}

return M
