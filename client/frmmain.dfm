object FormMain: TFormMain
  Left = 0
  Top = 0
  Caption = 'AdvancedTrader Client'
  ClientHeight = 481
  ClientWidth = 1180
  Color = clBtnFace
  Constraints.MinHeight = 360
  Constraints.MinWidth = 760
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnCloseQuery = FormCloseQuery
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  OnShow = FormShow
  TextHeight = 15
  object PageControl: TPageControl
    Left = 0
    Top = 0
    Width = 1000
    Height = 462
    ActivePage = TabSheetLog
    Align = alClient
    TabOrder = 0
    ExplicitWidth = 998
    ExplicitHeight = 454
    object TabSheetLog: TTabSheet
      Caption = 'Log'
      object MemoLog: TMemo
        Left = 0
        Top = 0
        Width = 992
        Height = 391
        Align = alClient
        Font.Charset = DEFAULT_CHARSET
        Font.Color = clWindowText
        Font.Height = -12
        Font.Name = 'Consolas'
        Font.Style = []
        MaxLength = 2147483647
        ParentFont = False
        ReadOnly = True
        ScrollBars = ssBoth
        TabOrder = 0
        WordWrap = False
        ExplicitTop = 2
      end
      object PanelLog: TPanel
        Left = 0
        Top = 391
        Width = 992
        Height = 41
        Align = alBottom
        BevelOuter = bvNone
        TabOrder = 1
        ExplicitTop = 383
        ExplicitWidth = 990
        object ButtonReadNow: TButton
          Left = 8
          Top = 8
          Width = 113
          Height = 25
          Caption = 'Read all files now'
          TabOrder = 0
          OnClick = MenuItemReadNowClick
        end
        object ButtonClearLog: TButton
          Left = 127
          Top = 8
          Width = 89
          Height = 25
          Caption = 'Clear window'
          TabOrder = 1
          OnClick = ButtonClearLogClick
        end
        object ButtonOpenLogFolder: TButton
          Left = 222
          Top = 8
          Width = 113
          Height = 25
          Caption = 'Open log folder'
          TabOrder = 2
          OnClick = ButtonOpenLogFolderClick
        end
      end
    end
    object TabSheetSales: TTabSheet
      Caption = 'Sales'
      ImageIndex = 3
      OnResize = TabSheetSalesResize
      object PanelSalesFilter: TPanel
        Left = 0
        Top = 0
        Width = 992
        Height = 39
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object ComboBoxPeriod: TComboBox
          Left = 8
          Top = 8
          Width = 121
          Height = 23
          Style = csDropDownList
          ItemIndex = 2
          TabOrder = 0
          Text = 'Last 30 days'
          OnChange = SalesFilterChange
          Items.Strings = (
            'Today'
            'Last 7 days'
            'Last 30 days'
            'All')
        end
        object ComboBoxGuild: TComboBox
          Left = 135
          Top = 8
          Width = 180
          Height = 23
          Style = csDropDownList
          ItemIndex = 0
          TabOrder = 1
          Text = 'All guilds'
          OnChange = SalesFilterChange
          Items.Strings = (
            'All guilds')
        end
        object CheckBoxOnlyOwn: TCheckBox
          Left = 325
          Top = 11
          Width = 100
          Height = 17
          Caption = 'Only my sales'
          TabOrder = 2
          OnClick = SalesFilterChange
        end
        object EditSearch: TEdit
          Left = 431
          Top = 8
          Width = 180
          Height = 23
          TabOrder = 3
          TextHint = 'Search item, seller or buyer'
          OnChange = SalesFilterChange
        end
        object ButtonExport: TButton
          Left = 617
          Top = 7
          Width = 110
          Height = 25
          Caption = 'Export to CSV...'
          Enabled = False
          TabOrder = 4
          OnClick = ButtonExportClick
        end
      end
      object DBGridSales: TDBGrid
        Left = 0
        Top = 39
        Width = 992
        Height = 364
        Align = alClient
        DataSource = DataSourceSales
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgTabs, dgRowSelect, dgAlwaysShowSelection, dgTitleClick, dgTitleHotTrack]
        ReadOnly = True
        TabOrder = 1
        TitleFont.Charset = DEFAULT_CHARSET
        TitleFont.Color = clWindowText
        TitleFont.Height = -12
        TitleFont.Name = 'Segoe UI'
        TitleFont.Style = []
        OnDrawColumnCell = DBGridSalesDrawColumnCell
        OnTitleClick = DBGridSalesTitleClick
        Columns = <
          item
            Expanded = False
            FieldName = 'sold_at'
            Title.Caption = 'Sold'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'item_name'
            Title.Caption = 'Item'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'quality_name'
            Title.Caption = 'Quality'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'quantity'
            Title.Alignment = taRightJustify
            Title.Caption = 'Quantity'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'price'
            Title.Alignment = taRightJustify
            Title.Caption = 'Price'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'per_unit'
            Title.Alignment = taRightJustify
            Title.Caption = 'Per unit'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'received'
            Title.Alignment = taRightJustify
            Title.Caption = 'Received'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'guild_name'
            Title.Caption = 'Guild'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'seller'
            Title.Caption = 'Seller'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'buyer'
            Title.Caption = 'Buyer'
            Visible = True
          end>
      end
      object PanelSalesTotal: TPanel
        Left = 0
        Top = 403
        Width = 992
        Height = 29
        Align = alBottom
        Alignment = taLeftJustify
        BevelOuter = bvNone
        BorderWidth = 8
        TabOrder = 2
      end
    end
    object TabSheetItems: TTabSheet
      Caption = 'Items'
      ImageIndex = 4
      OnResize = TabSheetItemsResize
      object PanelItemsFilter: TPanel
        Left = 0
        Top = 0
        Width = 992
        Height = 39
        Align = alTop
        BevelOuter = bvNone
        TabOrder = 0
        object EditItemSearch: TEdit
          Left = 8
          Top = 8
          Width = 307
          Height = 23
          TabOrder = 0
          TextHint = 'Search item name'
          OnChange = ItemsFilterChange
        end
        object CheckBoxOnlyUnnamed: TCheckBox
          Left = 325
          Top = 11
          Width = 180
          Height = 17
          Caption = 'Only items without a name'
          TabOrder = 1
          OnClick = ItemsFilterChange
        end
      end
      object DBGridItems: TDBGrid
        Left = 0
        Top = 39
        Width = 992
        Height = 364
        Align = alClient
        DataSource = DataSourceItems
        Options = [dgTitles, dgColumnResize, dgColLines, dgRowLines, dgTabs, dgRowSelect, dgAlwaysShowSelection, dgTitleClick, dgTitleHotTrack]
        ReadOnly = True
        TabOrder = 1
        TitleFont.Charset = DEFAULT_CHARSET
        TitleFont.Color = clWindowText
        TitleFont.Height = -12
        TitleFont.Name = 'Segoe UI'
        TitleFont.Style = []
        OnTitleClick = DBGridItemsTitleClick
        Columns = <
          item
            Expanded = False
            FieldName = 'item_name'
            Title.Caption = 'Item'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'quality_name'
            Title.Caption = 'Quality'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'level_name'
            Title.Caption = 'Level'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'item_id'
            Title.Alignment = taRightJustify
            Title.Caption = 'Item ID'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'sales'
            Title.Alignment = taRightJustify
            Title.Caption = 'Guild sales'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'last_sold_at'
            Title.Caption = 'Last sold'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'first_seen_at'
            Title.Caption = 'First seen'
            Visible = True
          end
          item
            Expanded = False
            FieldName = 'state_name'
            Title.Caption = 'Name'
            Visible = True
          end>
      end
      object PanelItemsTotal: TPanel
        Left = 0
        Top = 403
        Width = 992
        Height = 29
        Align = alBottom
        Alignment = taLeftJustify
        BevelOuter = bvNone
        BorderWidth = 8
        TabOrder = 2
      end
    end
    object TabSheetGuilds: TTabSheet
      Caption = 'Guilds'
      ImageIndex = 1
      object ListViewGuilds: TListView
        Left = 0
        Top = 0
        Width = 992
        Height = 432
        Align = alClient
        Columns = <
          item
            Caption = 'Guild'
            Width = 210
          end
          item
            Alignment = taRightJustify
            Caption = 'Sales stored'
            Width = 90
          end
          item
            Alignment = taRightJustify
            Caption = 'In the game file'
            Width = 100
          end
          item
            Caption = 'Newest sale'
            Width = 150
          end
          item
            Alignment = taRightJustify
            Caption = 'Holes (30 days)'
            Width = 100
          end
          item
            AutoSize = True
            Caption = 'Problem'
          end>
        ReadOnly = True
        RowSelect = True
        SortType = stText
        TabOrder = 0
        ViewStyle = vsReport
      end
    end
    object TabSheetOptions: TTabSheet
      Caption = 'Options'
      ImageIndex = 2
      DesignSize = (
        992
        432)
      object LabelEsoFolder: TLabel
        Left = 16
        Top = 168
        Width = 245
        Height = 15
        Caption = 'ESO folder ("live" inside "Elder Scrolls Online"):'
      end
      object LabelEsoFolderHint: TLabel
        Left = 16
        Top = 218
        Width = 85
        Height = 15
        Caption = 'Leave empty for'
      end
      object CheckBoxVerbose: TCheckBox
        Left = 16
        Top = 16
        Width = 601
        Height = 17
        Caption = 
          'Verbose log: every file, every new sale and every calculated pri' +
          'ce'
        TabOrder = 0
        OnClick = CheckBoxVerboseClick
      end
      object CheckBoxLogToFile: TCheckBox
        Left = 16
        Top = 40
        Width = 601
        Height = 17
        Caption = 'Also write the log to a file (one per day, kept for 14 days)'
        TabOrder = 1
      end
      object CheckBoxStartWithWindows: TCheckBox
        Left = 16
        Top = 64
        Width = 601
        Height = 17
        Caption = 'Start with Windows'
        TabOrder = 2
      end
      object CheckBoxCloseToTray: TCheckBox
        Left = 16
        Top = 88
        Width = 601
        Height = 17
        Caption = 'Closing the window keeps the program running in the tray'
        TabOrder = 3
      end
      object CheckBoxUpdateSites: TCheckBox
        Left = 16
        Top = 112
        Width = 737
        Height = 17
        Caption = 
          'Update ESO-Hub'#39's and TTC'#39's prices when they are over 20 hours ol' +
          'd, by running their programs for a moment'
        TabOrder = 4
      end
      object CheckBoxUpdateSitesAtGameStart: TCheckBox
        Left = 16
        Top = 136
        Width = 737
        Height = 17
        Caption = 
          'Also run their programs each time ESO is started, however old th' +
          'e prices are'
        TabOrder = 5
      end
      object EditEsoFolder: TEdit
        Left = 16
        Top = 189
        Width = 873
        Height = 23
        Anchors = [akLeft, akTop, akRight]
        TabOrder = 6
      end
      object ButtonBrowse: TButton
        Left = 895
        Top = 188
        Width = 82
        Height = 25
        Anchors = [akTop, akRight]
        Caption = 'Browse...'
        TabOrder = 7
        OnClick = ButtonBrowseClick
      end
      object ButtonSave: TButton
        Left = 16
        Top = 252
        Width = 97
        Height = 25
        Caption = 'Save options'
        TabOrder = 8
        OnClick = ButtonSaveClick
      end
    end
  end
  object StatusBar: TStatusBar
    Left = 0
    Top = 462
    Width = 1000
    Height = 19
    Panels = <>
    SimplePanel = True
    ExplicitTop = 454
    ExplicitWidth = 998
  end
  object DataSourceSales: TDataSource
    Left = 680
    Top = 144
  end
  object DataSourceItems: TDataSource
    Left = 680
    Top = 200
  end
  object TrayIcon: TTrayIcon
    Hint = 'AdvancedTrader client'
    PopupMenu = PopupMenuTray
    OnDblClick = MenuItemShowClick
    Left = 504
    Top = 80
  end
  object PopupMenuTray: TPopupMenu
    Left = 584
    Top = 80
    object MenuItemShow: TMenuItem
      Caption = 'Show'
      Default = True
      OnClick = MenuItemShowClick
    end
    object MenuItemReadNow: TMenuItem
      Caption = 'Read all files now'
      OnClick = MenuItemReadNowClick
    end
    object N1: TMenuItem
      Caption = '-'
    end
    object MenuItemExit: TMenuItem
      Caption = 'Exit'
      OnClick = MenuItemExitClick
    end
  end
  object TimerRefresh: TTimer
    Enabled = False
    Interval = 250
    OnTimer = TimerRefreshTimer
    Left = 504
    Top = 144
  end
  object Options: TOptionObject
    DefRegRoot = -2147483647
    DisplayWarnings = False
    SuppressError = True
    UseRegistry = True
    OverwriteRegistry = True
    Left = 584
    Top = 144
  end
  object FileOpenDialogFolder: TFileOpenDialog
    FavoriteLinks = <>
    FileTypes = <>
    Options = [fdoPickFolders, fdoForceFileSystem, fdoPathMustExist]
    Title = 'Choose the "live" folder of Elder Scrolls Online'
    Left = 680
    Top = 80
  end
  object FileSaveDialogExport: TFileSaveDialog
    DefaultExtension = 'csv'
    FavoriteLinks = <>
    FileTypes = <
      item
        DisplayName = 'Comma-separated values (*.csv)'
        FileMask = '*.csv'
      end>
    Options = [fdoOverWritePrompt, fdoForceFileSystem, fdoPathMustExist]
    Title = 'Export sales'
    Left = 680
    Top = 144
  end
end
