object DataModuleSales: TDataModuleSales
  Height = 220
  Width = 420
  object UniConnection: TUniConnection
    ProviderName = 'SQLite'
    SpecificOptions.Strings = (
      'SQLite.Direct=True'
      'SQLite.UseUnicode=True'
      'SQLite.IntegerAsLargeInt=True'
      'SQLite.LockingMode=lmNormal'
      'SQLite.JournalMode=jmWAL'
      'SQLite.BusyTimeout=10000')
    LoginPrompt = False
    Left = 56
    Top = 32
  end
  object UniQuerySales: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT s.sale_time, n.name AS item_name, n.quality,'
      's.quantity, s.price, g.name AS guild_name,'
      's.seller, s.buyer, s.own'
      'FROM sales s'
      'LEFT JOIN items n ON n.item_key = s.item_key'
      'LEFT JOIN guild_names g ON g.guild_id = s.guild_id'
      'WHERE s.sale_time >= :since'
      'AND (:guild_id = 0 OR s.guild_id = :guild_id)'
      'AND (:only_own = 0 OR s.own = 1)'
      'AND &words'
      'ORDER BY &order')
    ReadOnly = True
    SpecificOptions.Strings = (
      'SQLite.FetchAll=True')
    OnCalcFields = UniQuerySalesCalcFields
    Left = 176
    Top = 32
    object FieldSaleTime: TLargeintField
      FieldName = 'sale_time'
    end
    object FieldSoldAt: TDateTimeField
      FieldKind = fkCalculated
      FieldName = 'sold_at'
      DisplayFormat = 'ddddd t'
      Calculated = True
    end
    object FieldItemName: TWideStringField
      FieldName = 'item_name'
      Size = 255
    end
    object FieldQuality: TLargeintField
      FieldName = 'quality'
    end
    object FieldQualityName: TStringField
      FieldKind = fkCalculated
      FieldName = 'quality_name'
      Calculated = True
    end
    object FieldQuantity: TLargeintField
      FieldName = 'quantity'
      DisplayFormat = '#,##0'
    end
    object FieldPrice: TLargeintField
      FieldName = 'price'
      DisplayFormat = '#,##0'
    end
    object FieldPerUnit: TFloatField
      FieldKind = fkCalculated
      FieldName = 'per_unit'
      OnGetText = FieldPerUnitGetText
      Calculated = True
    end
    object FieldReceived: TLargeintField
      FieldKind = fkCalculated
      FieldName = 'received'
      DisplayFormat = '#,##0'
      Calculated = True
    end
    object FieldGuildName: TWideStringField
      FieldName = 'guild_name'
      Size = 100
    end
    object FieldSeller: TWideStringField
      FieldName = 'seller'
      OnGetText = AccountGetText
      Size = 100
    end
    object FieldBuyer: TWideStringField
      FieldName = 'buyer'
      OnGetText = AccountGetText
      Size = 100
    end
    object FieldOwn: TLargeintField
      FieldName = 'own'
    end
  end
  object UniQueryTotals: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT COUNT(*), SUM(s.price), SUM(s.own),'
      'SUM(s.own * s.price),'
      'SUM(s.own * (s.price - s.price * :cut / 100))'
      'FROM sales s'
      'LEFT JOIN items n ON n.item_key = s.item_key'
      'WHERE s.sale_time >= :since'
      'AND (:guild_id = 0 OR s.guild_id = :guild_id)'
      'AND (:only_own = 0 OR s.own = 1)'
      'AND &words')
    ReadOnly = True
    Left = 176
    Top = 96
  end
  object UniQueryGuilds: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT guild_id, name FROM guild_names'
      'ORDER BY place, name COLLATE NOCASE')
    ReadOnly = True
    Left = 312
    Top = 32
  end
  object UniQueryItems: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT n.item_id, n.name AS item_name, n.quality, n.level,'
      'n.sales, n.last_sold, n.first_seen, n.name_state'
      'FROM items n'
      'WHERE (:only_unnamed = 0 OR n.name_state <> 1)'
      'AND &words'
      'ORDER BY &order'
      'LIMIT :most')
    ReadOnly = True
    SpecificOptions.Strings = (
      'SQLite.FetchAll=True')
    OnCalcFields = UniQueryItemsCalcFields
    Left = 176
    Top = 160
    object FieldItemId: TLargeintField
      FieldName = 'item_id'
    end
    object FieldListName: TWideStringField
      FieldName = 'item_name'
      Size = 255
    end
    object FieldListQuality: TLargeintField
      FieldName = 'quality'
    end
    object FieldListQualityName: TStringField
      FieldKind = fkCalculated
      FieldName = 'quality_name'
      Calculated = True
    end
    object FieldLevel: TLargeintField
      FieldName = 'level'
    end
    object FieldLevelName: TStringField
      FieldKind = fkCalculated
      FieldName = 'level_name'
      Calculated = True
    end
    object FieldSales: TLargeintField
      FieldName = 'sales'
      DisplayFormat = '#,##0'
    end
    object FieldLastSold: TLargeintField
      FieldName = 'last_sold'
    end
    object FieldLastSoldAt: TDateTimeField
      FieldKind = fkCalculated
      FieldName = 'last_sold_at'
      DisplayFormat = 'ddddd t'
      Calculated = True
    end
    object FieldFirstSeen: TLargeintField
      FieldName = 'first_seen'
    end
    object FieldFirstSeenAt: TDateTimeField
      FieldKind = fkCalculated
      FieldName = 'first_seen_at'
      DisplayFormat = 'ddddd'
      Calculated = True
    end
    object FieldNameState: TLargeintField
      FieldName = 'name_state'
    end
    object FieldStateName: TStringField
      FieldKind = fkCalculated
      FieldName = 'state_name'
      Size = 40
      Calculated = True
    end
  end
  object UniQueryItemTotals: TUniQuery
    Connection = UniConnection
    SQL.Strings = (
      'SELECT COUNT(*),'
      'SUM(CASE WHEN n.name_state = 0 THEN 1 ELSE 0 END)'
      'FROM items n'
      'WHERE (:only_unnamed = 0 OR n.name_state <> 1)'
      'AND &words')
    ReadOnly = True
    Left = 312
    Top = 160
  end
end
