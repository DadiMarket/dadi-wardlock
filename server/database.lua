-- The functions that the other modules receive as `db`, on top of oxmysql. They wait, and raise an error if it fails.
Wardlock = Wardlock or {}

Wardlock.Database = {
  query = function(sql, values) return MySQL.query.await(sql, values) end,
  update = function(sql, values) return MySQL.update.await(sql, values) end,
  transaction = function(queries) return MySQL.transaction.await(queries) end,
}
