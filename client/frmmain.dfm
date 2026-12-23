object FormMain: TFormMain
  Left = 0
  Top = 0
  Caption = 'AdvancedTrader Client'
  ClientHeight = 481
  ClientWidth = 864
  Color = clBtnFace
  Constraints.MinHeight = 360
  Constraints.MinWidth = 640
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnCloseQuery = FormCloseQuery
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 15
  object PageControl: TPageControl
    Left = 0
    Top = 0
    Width = 864
    Height = 462
    ActivePage = TabSheetLog
    Align = alClient
    TabOrder = 0
    object TabSheetLog: TTabSheet
      Caption = 'Log'
      object MemoLog: TMemo
        Left = 0
        Top = 0
        Width = 856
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
      end
      object PanelLog: TPanel
        Left = 0
        Top = 391
        Width = 856
        Height = 41
        Align = alBottom
        BevelOuter = bvNone
        TabOrder = 1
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
    object TabSheetGuilds: TTabSheet
      Caption = 'Guilds'
      ImageIndex = 1
      object ListViewGuilds: TListView
        Left = 0
        Top = 0
        Width = 856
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
        856
        432)
      object LabelEsoFolder: TLabel
        Left = 16
        Top = 120
        Width = 266
        Height = 15
        Caption = 'ESO folder ("live" inside "Elder Scrolls Online"):'
      end
      object LabelEsoFolderHint: TLabel
        Left = 16
        Top = 170
        Width = 86
        Height = 15
        Caption = 'Leave empty for'
      end
      object CheckBoxVerbose: TCheckBox
        Left = 16
        Top = 16
        Width = 601
        Height = 17
        Caption = 'Verbose log: every file, every new sale and every calculated price'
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
      object EditEsoFolder: TEdit
        Left = 16
        Top = 141
        Width = 737
        Height = 23
        Anchors = [akLeft, akTop, akRight]
        TabOrder = 4
      end
      object ButtonBrowse: TButton
        Left = 759
        Top = 140
        Width = 82
        Height = 25
        Anchors = [akTop, akRight]
        Caption = 'Browse...'
        TabOrder = 5
        OnClick = ButtonBrowseClick
      end
      object ButtonSave: TButton
        Left = 16
        Top = 204
        Width = 97
        Height = 25
        Caption = 'Save options'
        TabOrder = 6
        OnClick = ButtonSaveClick
      end
    end
  end
  object StatusBar: TStatusBar
    Left = 0
    Top = 462
    Width = 864
    Height = 19
    Panels = <>
    SimplePanel = True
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
    Options = [fdoPickFolders, fdoPathMustExist, fdoForceFileSystem]
    Title = 'Choose the "live" folder of Elder Scrolls Online'
    Left = 680
    Top = 80
  end
end
