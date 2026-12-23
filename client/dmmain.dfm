object DataModuleMain: TDataModuleMain
  Height = 320
  Width = 480
  object SQLiteUniProvider: TSQLiteUniProvider
    Left = 56
    Top = 96
  end
  object UniConnection: TUniConnection
    ProviderName = 'SQLite'
    LoginPrompt = False
    Left = 56
    Top = 32
  end
  object UniQueryInsertSale: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'INSERT INTO sales'
      '(server, event_id, guild_id, sale_time, item_id, item_key,'
      'quantity, price, tax, own)'
      'VALUES'
      '(:server, :event_id, :guild_id, :sale_time, :item_id, :item_key,'
      ':quantity, :price, :tax, :own)')
    Left = 176
    Top = 32
  end
  object UniQueryMarkOwn: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'UPDATE sales SET own = 1'
      'WHERE server = :server AND event_id = :event_id')
    Left = 176
    Top = 96
  end
  object UniQueryRecentSales: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT item_key, quantity, price FROM sales'
      'WHERE sale_time >= :since')
    ReadOnly = True
    UniDirectional = True
    Left = 312
    Top = 32
  end
  object UniQueryKnownSales: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT event_id, own FROM sales WHERE server = :server')
    ReadOnly = True
    UniDirectional = True
    Left = 312
    Top = 96
  end
  object UniQueryGuildCount: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT COUNT(*) FROM sales'
      'WHERE server = :server AND guild_id = :guild_id')
    ReadOnly = True
    Left = 312
    Top = 160
  end
  object UniQueryOwnSales: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT sale_time, guild_id, item_key, quantity, price, tax'
      'FROM sales WHERE own = 1 AND sale_time >= :since'
      'ORDER BY sale_time DESC')
    ReadOnly = True
    Left = 176
    Top = 160
  end
  object UniQuerySchemaVersion: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'PRAGMA user_version')
    ReadOnly = True
    Left = 312
    Top = 224
  end
  object UniQueryInsertFact: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'INSERT OR IGNORE INTO item_facts (answer) VALUES (:answer)')
    Left = 56
    Top = 160
  end
  object UniQueryFacts: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT answer FROM item_facts')
    ReadOnly = True
    UniDirectional = True
    Left = 176
    Top = 224
  end
end
