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
      'quantity, price, tax, own,'
      'event_type, seller_number, seller, buyer_number, buyer,'
      'enchantment_id, enchantment_subtype, enchantment_level)'
      'VALUES'
      '(:server, :event_id, :guild_id, :sale_time, :item_id, :item_key,'
      ':quantity, :price, :tax, :own,'
      ':event_type, :seller_number, :seller, :buyer_number,'
      ':buyer, :enchantment_id, :enchantment_subtype,'
      ':enchantment_level)')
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
      end
      item
        DataType = ftUnknown
        Name = 'event_type'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'seller_number'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'seller'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'buyer_number'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'buyer'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'enchantment_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'enchantment_subtype'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'enchantment_level'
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
      'SELECT event_id, own, event_type FROM sales'
      'WHERE server = :server')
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
  object UniQueryCompleteSale: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'UPDATE sales SET'
      'event_type = :event_type, seller_number = :seller_number,'
      'seller = :seller, buyer_number = :buyer_number,'
      'buyer = :buyer, enchantment_id = :enchantment_id,'
      'enchantment_subtype = :enchantment_subtype,'
      'enchantment_level = :enchantment_level'
      'WHERE server = :server AND event_id = :event_id')
    Left = 530
    Top = 40
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'event_type'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'seller_number'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'seller'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'buyer_number'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'buyer'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'enchantment_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'enchantment_subtype'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'enchantment_level'
        Value = nil
      end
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
  object UniQueryInsertEvent: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'INSERT OR IGNORE INTO guild_events'
      '(server, event_id, guild_id, category, event_time,'
      'event_type, account_number, account, other_account_number,'
      'other_account, rank, item_key, quantity, currency, amount,'
      'kiosk, keep_id, campaign_id)'
      'VALUES'
      '(:server, :event_id, :guild_id, :category, :event_time,'
      ':event_type, :account_number, :account,'
      ':other_account_number, :other_account, :rank, :item_key,'
      ':quantity, :currency, :amount, :kiosk, :keep_id,'
      ':campaign_id)')
    Left = 530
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
      end
      item
        DataType = ftUnknown
        Name = 'guild_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'category'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'event_time'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'event_type'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'account_number'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'account'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'other_account_number'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'other_account'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'rank'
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
        Name = 'currency'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'amount'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'kiosk'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'keep_id'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'campaign_id'
        Value = nil
      end>
  end
  object UniQueryItems: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT'
      'item_key, item_id, name, quality, level, special_type,'
      'item_type, trait, armor_weight, name_state, sales,'
      'last_sold, first_seen'
      'FROM items')
    ReadOnly = True
    UniDirectional = True
    Left = 70
    Top = 360
  end
  object UniQueryItemSales: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT item_key, COUNT(*), MAX(sale_time) FROM sales'
      'GROUP BY item_key'
      'UNION ALL'
      'SELECT DISTINCT item_key, 0, 0 FROM guild_events'
      'WHERE item_key <> '''''
      'AND item_key NOT IN (SELECT item_key FROM sales)')
    ReadOnly = True
    UniDirectional = True
    Left = 220
    Top = 360
  end
  object UniQueryStoreItem: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'INSERT OR REPLACE INTO items'
      '(item_key, item_id, name, quality, level, special_type,'
      'item_type, trait, armor_weight, name_state, sales,'
      'last_sold, first_seen)'
      'VALUES'
      '(:item_key, :item_id, :name, :quality, :level,'
      ':special_type, :item_type, :trait, :armor_weight,'
      ':name_state, :sales, :last_sold, :first_seen)')
    Left = 70
    Top = 440
    ParamData = <
      item
        DataType = ftUnknown
        Name = 'item_key'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'item_id'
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
      end
      item
        DataType = ftUnknown
        Name = 'level'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'special_type'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'item_type'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'trait'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'armor_weight'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'name_state'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'sales'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'last_sold'
        Value = nil
      end
      item
        DataType = ftUnknown
        Name = 'first_seen'
        Value = nil
      end>
  end
  object UniQueryWaitingItems: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT item_key FROM items WHERE name_state = 0'
      'ORDER BY item_key')
    ReadOnly = True
    UniDirectional = True
    Left = 220
    Top = 440
  end
end
