object DataModuleMain: TDataModuleMain
  Height = 538
  Width = 707
  PixelsPerInch = 120
  object SQLiteUniProvider: TSQLiteUniProvider
    Left = 70
    Top = 120
  end
  object UniConnection: TUniConnection
    ProviderName = 'SQLite'
    LoginPrompt = False
    Left = 70
    Top = 40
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
    Left = 220
    Top = 40
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'server'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'event_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'guild_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'sale_time'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'item_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'item_key'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'quantity'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'price'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'tax'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'own'
        Value = nil
      end>
  end
  object UniQueryMarkOwn: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'UPDATE sales SET own = 1'
      'WHERE server = :server AND event_id = :event_id')
    Left = 220
    Top = 120
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'server'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'event_id'
        Value = nil
      end>
  end
  object UniQueryRecentSales: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT item_key, quantity, price FROM sales'
      'WHERE sale_time >= :since')
    ReadOnly = True
    UniDirectional = True
    Left = 390
    Top = 40
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'since'
        Value = nil
      end>
  end
  object UniQueryKnownSales: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT event_id, own FROM sales WHERE server = :server')
    ReadOnly = True
    UniDirectional = True
    Left = 390
    Top = 120
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'server'
        Value = nil
      end>
  end
  object UniQueryGuildCount: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT COUNT(*) FROM sales'
      'WHERE server = :server AND guild_id = :guild_id')
    ReadOnly = True
    Left = 390
    Top = 200
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'server'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'guild_id'
        Value = nil
      end>
  end
  object UniQuerySoldItems: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT item_key FROM sales GROUP BY item_key'
      'ORDER BY MAX(own) DESC, MAX(sale_time) DESC')
    ReadOnly = True
    UniDirectional = True
    Left = 220
    Top = 200
  end
  object UniQueryItemNames: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT s.item_key, n.name, n.quality'
      'FROM (SELECT DISTINCT item_key FROM sales) s'
      'LEFT JOIN item_names n ON n.item_key = s.item_key')
    ReadOnly = True
    SpecificOptions.Strings = (
      'SQLite.FetchAll=True')
    Left = 70
    Top = 360
  end
  object UniQueryStoreItemName: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'INSERT OR REPLACE INTO item_names (item_key, name, quality)'
      'VALUES (:item_key, :name, :quality)')
    Left = 220
    Top = 360
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'item_key'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'name'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'quality'
        Value = nil
      end>
  end
  object UniQueryGuildNames: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT s.guild_id, n.name, n.place'
      'FROM (SELECT DISTINCT guild_id FROM sales) s'
      'LEFT JOIN guild_names n ON n.guild_id = s.guild_id')
    ReadOnly = True
    SpecificOptions.Strings = (
      'SQLite.FetchAll=True')
    Left = 390
    Top = 360
  end
  object UniQueryStoreGuildName: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'INSERT OR REPLACE INTO guild_names (guild_id, name, place)'
      'VALUES (:guild_id, :name, :place)')
    Left = 530
    Top = 360
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'guild_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'name'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'place'
        Value = nil
      end>
  end
  object UniQuerySchemaVersion: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'PRAGMA user_version')
    ReadOnly = True
    Left = 390
    Top = 280
  end
  object UniQueryInsertFact: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'INSERT OR IGNORE INTO item_facts (answer) VALUES (:answer)')
    Left = 70
    Top = 200
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'answer'
        Value = nil
      end>
  end
  object UniQueryFacts: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT answer FROM item_facts')
    ReadOnly = True
    UniDirectional = True
    Left = 220
    Top = 280
  end
end
