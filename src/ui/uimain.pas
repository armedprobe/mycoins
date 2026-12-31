unit UIMain;

{$mode objfpc}{$H+}{$codepage utf8}
{ Главная форма: тулбар, грид-карточка позиций, статусбар. }

interface

uses
  Classes, SysUtils, DateUtils, Forms, Controls, Graphics, Dialogs,
  Menus, ExtCtrls, ActnList, LCLType, Math,
  laz.VirtualTrees,
  tyControls.Button, tyControls.ComboBox, tyControls.Panel,
  tyControls.TyLabel, tyControls.StatusBar, tyControls.Controller,
  tyControls.Types, tyControls.Dialogs,
  UINumFmt, UIGrid, UIBuyForm, UISellForm, UICsvImportForm,
  UICsvImportResult,
  CoreTypes, CoreView, CoreApp, CoreAppDb, CoreCoinList, CoreCsvImport,
  CoreQuoteRefresh,
  UIDialogs, UIStartupForm,
  InfraCoinGecko, InfraNbrb;

type
  TFormMain = class(TForm)
    actnList: TActionList;
    actOpenDb: TAction;
    actNewDb: TAction;
    actCopyDb: TAction;
    actMoveDb: TAction;
    actImportCsv: TAction;
    actQuit: TAction;
    actBack: TAction;
    actBuy: TAction;
    actSell: TAction;
    actEdit: TAction;
    actDelete: TAction;
    actRefresh: TAction;
    actSmallBalances: TAction;
    actRefreshRates: TAction;
    actRefreshQuotes: TAction;
    actRefreshCoins: TAction;
    actChangeBase: TAction;
    actChangePortfolio: TAction;
    actAbout: TAction;
    mnuMain: TMainMenu;
    mnuFile: TMenuItem;
    mnuOpenDb: TMenuItem;
    mnuNewDb: TMenuItem;
    mnuRecent: TMenuItem;
    mnuCopyDb: TMenuItem;
    mnuMoveDb: TMenuItem;
    mnuImportCsv: TMenuItem;
    mnuFileSep: TMenuItem;
    mnuQuit: TMenuItem;
    mnuService: TMenuItem;
    mnuRefreshRates: TMenuItem;
    mnuRefreshQuotes: TMenuItem;
    mnuRefreshCoins: TMenuItem;
    mnuServiceSep: TMenuItem;
    mnuRefreshView: TMenuItem;
    mnuSmallBalances: TMenuItem;
    mnuHelp: TMenuItem;
    mnuAbout: TMenuItem;
    pnlTop: TTyPanel;
    btnBack: TTyButton;
    btnBuy: TTyButton;
    btnSell: TTyButton;
    btnDelete: TTyButton;
    btnRefresh: TTyButton;
    lblBase: TTyLabel;
    cboBase: TTyComboBox;
    lblPortfolio: TTyLabel;
    cboPortfolio: TTyComboBox;
    sbMain: TTyStatusBar;
    {$warn 5024 off}
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure ActionsUpdate(AAction: TBasicAction; var Handled: Boolean);
    procedure NotImplemented(Sender: TObject);
    procedure actOpenDbExecute(Sender: TObject);
    procedure actNewDbExecute(Sender: TObject);
    procedure actCopyDbExecute(Sender: TObject);
    procedure actMoveDbExecute(Sender: TObject);
    procedure mnuRecentItemClick(Sender: TObject);
    procedure actEditExecute(Sender: TObject);
    procedure actImportCsvExecute(Sender: TObject);
    procedure actBackExecute(Sender: TObject);
    procedure actBuyExecute(Sender: TObject);
    procedure actSellExecute(Sender: TObject);
    procedure actDeleteExecute(Sender: TObject);
    procedure RefreshExecute(Sender: TObject);
    procedure RefreshRatesExecute(Sender: TObject);
    procedure RefreshQuotesExecute(Sender: TObject);
    procedure RefreshCoinsExecute(Sender: TObject);
    procedure QuitExecute(Sender: TObject);
    procedure cboBaseChange(Sender: TObject);
    procedure cboPortfolioChange(Sender: TObject);
    procedure actSmallBalancesExecute(Sender: TObject);
    procedure GridGetCellAssets(Sender: TObject; const ARow: TGridRow;
      ACol: Integer; var AText: string; var AStyle: TGridStyle);
    procedure GridGetCellDeals(Sender: TObject; const ARow: TGridRow;
      ACol: Integer; var AText: string; var AStyle: TGridStyle);
    procedure GridCompareAssets(Sender: TObject; const A, B: TGridRow;
      ACol: Integer; var AResult: Integer);
    procedure GridCompareDeals(Sender: TObject; const A, B: TGridRow;
      ACol: Integer; var AResult: Integer);
    procedure GridDblClick(Sender: TObject);
    procedure GridKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  private
    FApp: TCoreApp;
    FAppDb: TAppDb;
    FRefresher: TQuoteRefresher;
    FView: TMainView;
    FGrid: TGridCard;
    FRecentPaths: TRecentPaths;
    FDefaultDataDir: string;
    FPositions: TPositionRows;
    FDeals: TOpRows;
    FDealSymbol: string;
    FPortfolios: TPortfolios;
    FDisplayRate: Double;
    FHasDisplayRate: Boolean;
    FAssetsState: TGridState;
    FAssetsFocusCoin: string;
    FLastReloadReason: string;
    procedure PlaceOnMonitorAt(const AValue: string);
    procedure CreateGrid;
    procedure SetupAssetsView;
    procedure SetupDealsView;
    procedure BuildDeals(const ACoinID: string);
    procedure CaptureAssetsState;
    function AssetIndexOfCoin(const ACoinID: string): Integer;
    function DealIndexOfOp(AKind: TOpKind; AID: Int64): Integer;
    function FocusedAssetCoin: string;
    procedure OpenSelectedAsset;
    procedure OpenFocusedRow;
    procedure BackToList;
    procedure RestoreAssetsView(AWithColumns: Boolean);
    procedure InitFilters;
    procedure Reload;
    function SelectedPortfolioID: Int64;
    function CalcCurrency: string;
    function FocusedOp: TOpRow;
    procedure NewOp(AKind: TOpKind);
    procedure SetPnlCell(AValue: Double; out AText: string;
      out AStyle: TGridStyle);
    procedure SetMissingCell(out AText: string; out AStyle: TGridStyle);
    function DisplayMoney(AValueUSD: Double): string;
    function DisplayPnl(AValueUSD: Double): string;
    function FocusedRowIsOp: Boolean;
    procedure Say(const Msg: string);
    procedure StartRefresher;
    procedure StopRefresher;
    procedure StartupQuotes(Data: PtrInt);
    procedure QuotesDone(const AResult: TQuoteRefreshResult);
    function ViewRowCount: Integer;
    procedure UpdateStatus;
    procedure UpdateAssetsStatus;
    procedure UpdateDealsStatus;
    procedure UpdateCaption;
    procedure RefreshRecentMenu;
    procedure SwitchDatabase;
    function ShowOpenDbDialog(const ATitle, ADefaultDir: string): string;
    function ShowSaveDbDialog(const ATitle, ADefaultDir,
      ADefaultName: string): string;
  public
    function Boot(const ACmdDbPath: string): Boolean;
  end;

const
  { Идентификаторы колонок вида «список активов». }
  AColCoin = 0;
  AColQty = 1;
  AColAvgPrice = 2;
  AColPrice = 3;
  AColValue = 4;
  AColInvested = 5;
  AColPnl = 6;

  { Идентификаторы колонок вида «сделки монеты». }
  DColDate = 0;
  DColType = 1;
  DColCoin = 2;
  DColQty = 3;
  DColPrice = 4;
  DColAmount = 5;
  DColPnl = 6;
  DColPortfolio = 7;

  Dash = '—';

var
  FormMain: TFormMain;

implementation

const
  OpKindName: array [TOpKind] of string = ('Покупка', 'Продажа');

resourcestring
  rsRatesError = 'Курсы: %s';
  rsRatesUpdated = 'Курсы обновлены: %d пар';
  rsRatesUpToDate = 'Курсы уже обновлены сегодня (UTC)';
  rsQuotesUpdatedTime = 'Котировки обновлены: %s';
  rsQuotesFailed = 'Котировки не обновлены: %s';
  rsQuotesAlready = 'Котировки уже обновляются';
  rsCoinsError = 'Загрузка монет: %s';
  rsCoinsImported = 'Загружено монет: %d';
  rsNotImplemented = 'Ещё не реализовано: %s';
  rsStatusAssets = 'Активов %d · Инвестировано %s · Стоимость %s · P&L %s';
  rsStatusDeals = 'Сделок %d · Инвестировано %s · Стоимость %s · P&L %s';
  rsConfirmDelete = 'Удалить %s %s от %s?';
  rsConfirmTitle = 'Подтверждение';
  rsYes = 'Да';
  rsNo = 'Нет';
  rsMonitorAtFormat = '--monitor-at: ожидается X,Y, получено "%s"';
  rsMonitorAtOutside = '--monitor-at: точка %d,%d вне мониторов';
  rsCsvOpenTitle = 'Выбор CSV-файла';
  rsCsvFilter = 'CSV-файлы (*.csv)|*.csv';
  rsAppTitle = 'mycoins';
  rsMainCaption = 'mycoins — %s';
  rsDefaultDataDirName = '.mycoins';
  rsAppDbFileName = 'app.db';
  rsOpenDbTitle = 'Открыть базу данных';
  rsNewDbTitle = 'Новая база данных';
  rsCopyDbTitle = 'Скопировать базу данных';
  rsMoveDbTitle = 'Переместить базу данных';
  rsDbFilter = 'Базы данных mycoins (*.db)|*.db|Все файлы (*.*)|*.*';
  rsDefaultNewDbName = 'mycoins.db';
  rsCopyDone = 'Копия базы данных создана: %s';
  rsRecentMissing = 'Файл базы данных не найден: %s';
  rsDefaultCopyFormat = '"mycoins-"yyyy-mm-dd-hh-nn".db"';
  rsTwoMessages = '%s; %s';

{$R *.lfm}

{ Подтверждение удаления: библиотечный диалог TyControls, русские кнопки. }
function ConfirmDelete(const AMsg: string): Boolean;
var
  Dlg: TTyDialog;
  I: Integer;
  Btn: TTyButton;
begin
  Dlg := TyBuildMessageDialog(AMsg, mtConfirmation, [mbYes, mbNo],
    rsConfirmTitle);
  try
    for I := 0 to TyDialogButtonCount(Dlg) - 1 do
    begin
      Btn := TyDialogButton(Dlg, I);
      if Btn.ModalResult = mrYes then
        Btn.Caption := rsYes
      else if Btn.ModalResult = mrNo then
        Btn.Caption := rsNo;
    end;
    Result := Dlg.ShowModal = mrYes;
  finally
    Dlg.Free;
  end;
end;

{ TFormMain }

procedure TFormMain.FormCreate(Sender: TObject);
begin
  TyDefaultController.StyleOverride :=
    'TyButton.success { background: var(--success); color: #FFFFFF; border-color: var(--success); }' + LineEnding +
    'TyButton.success:hover { background: lighten(var(--success), 8%); }' + LineEnding +
    'TyButton.success:active { background: darken(var(--success), 8%); }' + LineEnding +
    'TyListBox { border-radius: 0px; }';
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--form-bg', TyRGB(244, 245, 247)));

  FApp := TCoreApp.Create;
  FAppDb := TAppDb.Create;
  FRefresher := nil;
  FView := TMainView.Create;
  FDefaultDataDir := IncludeTrailingPathDelimiter(GetUserDir)
    + rsDefaultDataDirName;

  if Application.HasOption('monitor-at') then
    PlaceOnMonitorAt(Application.GetOptionValue('monitor-at'));

  CreateGrid;
  SetupAssetsView;
  KeyPreview := True;
  OnKeyDown := @FormKeyDown;
end;

function TFormMain.Boot(const ACmdDbPath: string): Boolean;
var
  AppDbPath, DbPath, InitialError, SvcErr: string;
  Res: TFileOpResult;
begin
  Result := False;
  AppDbPath := IncludeTrailingPathDelimiter(FDefaultDataDir)
    + rsAppDbFileName;
  try
    ForceDirectories(FDefaultDataDir);
    FAppDb.Open(AppDbPath);
  except
    on E: Exception do
    begin
      ShowStartupError(E.Message);
      Exit;
    end;
  end;

  DbPath := '';
  InitialError := '';
  if ACmdDbPath <> '' then
  begin
    Res := FApp.OpenExisting(ACmdDbPath);
    if Res.Outcome <> fooOk then
    begin
      ShowStartupError(Res.Message);
      Exit;
    end;
    DbPath := FApp.CurrentPath;
  end
  else
  begin
    if FAppDb.StartupDbPath('', DbPath) then
    begin
      Res := FApp.OpenExisting(DbPath);
      if Res.Outcome <> fooOk then
      begin
        InitialError := Res.Message;
        DbPath := '';
      end;
    end;
    if DbPath = '' then
    begin
      if not RunStartupDialog(Self, FApp, FDefaultDataDir, InitialError,
        DbPath) then
        Exit;
    end;
    SvcErr := '';
    try
      FAppDb.RecordOpen(DbPath);
    except
      on E: Exception do
        SvcErr := E.Message;
    end;
    if SvcErr <> '' then
    begin
      ShowStartupError(SvcErr);
      Exit;
    end;
  end;

  UpdateCaption;
  InitFilters;
  FAssetsState := FGrid.GetState;
  FAssetsFocusCoin := '';
  RefreshRecentMenu;
  Reload;
  StartRefresher;
  Application.QueueAsyncCall(@StartupQuotes, 0);
  ActiveControl := FGrid;
  Result := True;
end;

procedure TFormMain.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  StopRefresher;
  if Assigned(FApp) then
    FApp.Close;
end;

procedure TFormMain.FormDestroy(Sender: TObject);
begin
  Application.RemoveAsyncCalls(Self);
  StopRefresher;
  if Assigned(FApp) then
  begin
    FApp.Close;
    FApp.Free;
    FApp := nil;
  end;
  FView.Free;
  FView := nil;
  FAppDb.Free;
  FAppDb := nil;
end;

procedure TFormMain.UpdateCaption;
begin
  if FApp.CurrentPath <> '' then
    Caption := Format(rsMainCaption, [ExtractFileName(FApp.CurrentPath)])
  else
    Caption := rsAppTitle;
end;

procedure TFormMain.RefreshRecentMenu;
var
  I: Integer;
  Item: TMenuItem;
begin
  mnuRecent.Clear;
  if Assigned(FAppDb) then
    FRecentPaths := FAppDb.RecentPaths
  else
    FRecentPaths := nil;
  for I := 0 to High(FRecentPaths) do
  begin
    Item := TMenuItem.Create(mnuRecent);
    Item.Caption := FRecentPaths[I];
    Item.Tag := I;
    Item.OnClick := @mnuRecentItemClick;
    mnuRecent.Add(Item);
  end;
  mnuRecent.Enabled := Length(FRecentPaths) > 0;
end;

function TFormMain.ShowOpenDbDialog(const ATitle,
  ADefaultDir: string): string;
var
  Dlg: TOpenDialog;
begin
  Result := '';
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := ATitle;
    Dlg.Filter := rsDbFilter;
    Dlg.InitialDir := ADefaultDir;
    Dlg.Options := [ofFileMustExist, ofPathMustExist, ofHideReadOnly,
      ofEnableSizing];
    if Dlg.Execute then
      Result := Dlg.FileName;
  finally
    Dlg.Free;
  end;
end;

function TFormMain.ShowSaveDbDialog(const ATitle, ADefaultDir,
  ADefaultName: string): string;
var
  Dlg: TSaveDialog;
begin
  Result := '';
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Title := ATitle;
    Dlg.Filter := rsDbFilter;
    Dlg.InitialDir := ADefaultDir;
    Dlg.FileName := ADefaultName;
    Dlg.DefaultExt := 'db';
    Dlg.Options := [ofPathMustExist, ofHideReadOnly, ofEnableSizing];
    if Dlg.Execute then
      Result := Dlg.FileName;
  finally
    Dlg.Free;
  end;
end;

procedure TFormMain.SwitchDatabase;
begin
  StopRefresher;
  FView.BackToList;
  SetupAssetsView;
  FAssetsState := FGrid.GetState;
  FAssetsFocusCoin := '';
  InitFilters;
  UpdateCaption;
  RefreshRecentMenu;
  Reload;
  StartRefresher;
  ActiveControl := FGrid;
end;

procedure TFormMain.actOpenDbExecute(Sender: TObject);
var
  Dir, P, SvcErr: string;
  Res: TFileOpResult;
begin
  if FApp.CurrentPath <> '' then
    Dir := ExtractFileDir(FApp.CurrentPath)
  else
    Dir := FDefaultDataDir;
  P := ShowOpenDbDialog(rsOpenDbTitle, Dir);
  if P = '' then
    Exit;
  StopRefresher;
  Res := FApp.OpenExisting(P);
  if Res.Outcome <> fooOk then
  begin
    StartRefresher;
    Say(Res.Message);
    Exit;
  end;
  SvcErr := '';
  try
    FAppDb.RecordOpen(FApp.CurrentPath);
  except
    on E: Exception do
      SvcErr := E.Message;
  end;
  SwitchDatabase;
  if SvcErr <> '' then
    Say(SvcErr);
end;

procedure TFormMain.actNewDbExecute(Sender: TObject);
var
  P, SvcErr: string;
  Res: TFileOpResult;
begin
  P := ShowSaveDbDialog(rsNewDbTitle, FDefaultDataDir,
    rsDefaultNewDbName);
  if P = '' then
    Exit;
  StopRefresher;
  Res := FApp.CreateNew(P, False);
  if Res.Outcome = fooOverwriteNeeded then
  begin
    if not ConfirmOverwriteFile(P) then
    begin
      StartRefresher;
      Exit;
    end;
    Res := FApp.CreateNew(P, True);
  end;
  if Res.Outcome <> fooOk then
  begin
    StartRefresher;
    Say(Res.Message);
    Exit;
  end;
  SvcErr := '';
  try
    FAppDb.RecordOpen(FApp.CurrentPath);
  except
    on E: Exception do
      SvcErr := E.Message;
  end;
  SwitchDatabase;
  if SvcErr <> '' then
    Say(SvcErr);
end;

procedure TFormMain.actCopyDbExecute(Sender: TObject);
var
  Dir, P, DefName, SvcErr: string;
  Res: TFileOpResult;
  WasOverwrite: Boolean;
begin
  if FApp.CurrentPath = '' then
    Exit;
  Dir := ExtractFileDir(FApp.CurrentPath);
  if Dir = '' then
    Dir := FDefaultDataDir;
  DefName := FormatDateTime(rsDefaultCopyFormat, Now);
  P := ShowSaveDbDialog(rsCopyDbTitle, Dir, DefName);
  if P = '' then
    Exit;
  WasOverwrite := False;
  Res := FApp.CopyDb(P, False);
  if Res.Outcome = fooOverwriteNeeded then
  begin
    if not ConfirmOverwriteFile(P) then
      Exit;
    WasOverwrite := True;
    Res := FApp.CopyDb(P, True);
  end;
  if Res.Outcome <> fooOk then
  begin
    Say(Res.Message);
    Exit;
  end;
  SvcErr := '';
  if WasOverwrite then
  begin
    try
      FAppDb.TouchRecentIfPresent(P);
    except
      on E: Exception do
        SvcErr := E.Message;
    end;
    RefreshRecentMenu;
  end;
  if SvcErr <> '' then
    Say(SvcErr)
  else
    Say(Format(rsCopyDone, [P]));
end;

procedure TFormMain.actMoveDbExecute(Sender: TObject);
var
  Dir, P, OldPath, SvcErr: string;
  Res: TFileOpResult;
begin
  if FApp.CurrentPath = '' then
    Exit;
  OldPath := FApp.CurrentPath;
  Dir := ExtractFileDir(OldPath);
  if Dir = '' then
    Dir := FDefaultDataDir;
  P := ShowSaveDbDialog(rsMoveDbTitle, Dir, ExtractFileName(OldPath));
  if P = '' then
    Exit;
  StopRefresher;
  Res := FApp.MoveDb(P, False);
  if Res.Outcome = fooOverwriteNeeded then
  begin
    if not ConfirmOverwriteFile(P) then
    begin
      StartRefresher;
      Exit;
    end;
    Res := FApp.MoveDb(P, True);
  end;
  if Res.Outcome <> fooOk then
  begin
    StartRefresher;
    Say(Res.Message);
    Exit;
  end;
  SvcErr := '';
  try
    FAppDb.RecordMove(OldPath, FApp.CurrentPath);
  except
    on E: Exception do
      SvcErr := E.Message;
  end;
  SwitchDatabase;
  if (SvcErr <> '') and (Res.Message <> '') then
    Say(Format(rsTwoMessages, [SvcErr, Res.Message]))
  else if SvcErr <> '' then
    Say(SvcErr)
  else if Res.Message <> '' then
    Say(Res.Message);
end;

procedure TFormMain.mnuRecentItemClick(Sender: TObject);
var
  I: Integer;
  P, SvcErr: string;
  Res: TFileOpResult;
begin
  I := TMenuItem(Sender).Tag;
  if (I < 0) or (I > High(FRecentPaths)) then
    Exit;
  P := FRecentPaths[I];
  if not FileExists(P) then
  begin
    SvcErr := '';
    try
      FAppDb.RemoveRecent(P);
    except
      on E: Exception do
        SvcErr := E.Message;
    end;
    RefreshRecentMenu;
    if SvcErr <> '' then
      Say(SvcErr)
    else
      Say(Format(rsRecentMissing, [P]));
    Exit;
  end;
  StopRefresher;
  Res := FApp.OpenExisting(P);
  if Res.Outcome <> fooOk then
  begin
    StartRefresher;
    Say(Res.Message);
    Exit;
  end;
  SvcErr := '';
  try
    FAppDb.RecordOpen(FApp.CurrentPath);
  except
    on E: Exception do
      SvcErr := E.Message;
  end;
  SwitchDatabase;
  if SvcErr <> '' then
    Say(SvcErr);
end;

{ --monitor-at=X,Y: центр рабочей области монитора, содержащего точку экрана. }
procedure TFormMain.PlaceOnMonitorAt(const AValue: string);
var
  Comma: Integer;
  P: TPoint;
  Mon: TMonitor;
  Area: TRect;
begin
  Comma := Pos(',', AValue);
  if (Comma = 0)
    or not TryStrToInt(Copy(AValue, 1, Comma - 1), P.X)
    or not TryStrToInt(Copy(AValue, Comma + 1, MaxInt), P.Y) then
    raise EArgumentException.CreateFmt(
      rsMonitorAtFormat, [AValue]);
  Mon := Screen.MonitorFromPoint(P, mdNull);
  if Mon = nil then
    raise EArgumentException.CreateFmt(
      rsMonitorAtOutside, [P.X, P.Y]);
  Area := Mon.WorkareaRect;
  Position := poDesigned;
  SetBounds(Area.Left + (Area.Width - Width) div 2,
    Area.Top + (Area.Height - Height) div 2, Width, Height);
end;

procedure TFormMain.CreateGrid;
begin
  FGrid := TGridCard.Create(Self);
  FGrid.Parent := Self;
  FGrid.Align := alClient;
  FGrid.BorderSpacing.Left := 16;
  FGrid.BorderSpacing.Top := 16;
  FGrid.BorderSpacing.Right := 16;
  FGrid.BorderSpacing.Bottom := 16;
  FGrid.TabOrder := 1;
  FGrid.OnDblClick := @GridDblClick;
  FGrid.OnKeyDown := @GridKeyDown;
end;

procedure TFormMain.SetupAssetsView;
begin
  FGrid.ClearColumns;
  FGrid.RowAsGroup := True;
  FGrid.OnGetCell := @GridGetCellAssets;
  FGrid.OnCompare := @GridCompareAssets;
  FGrid.AddColumn(AColCoin, 'Монета', 190, taLeftJustify, gkText);
  FGrid.AddColumn(AColQty, 'Количество', 110, taRightJustify, gkText);
  FGrid.AddColumn(AColAvgPrice, 'Цена входа', 150, taRightJustify, gkText);
  FGrid.AddColumn(AColPrice, 'Цена', 120, taRightJustify, gkText);
  FGrid.AddColumn(AColValue, 'Стоимость', 120, taRightJustify, gkText);
  FGrid.AddColumn(AColInvested, 'Инвестировано', 150, taRightJustify, gkText);
  FGrid.AddColumn(AColPnl, 'PNL', 110, taRightJustify, gkBadge);
  FGrid.SetDefaultSort(AColInvested, sdDescending);
  FGrid.ApplyDefaultSort;
end;

procedure TFormMain.SetupDealsView;
begin
  FGrid.ClearColumns;
  FGrid.RowAsGroup := False;
  FGrid.OnGetCell := @GridGetCellDeals;
  FGrid.OnCompare := @GridCompareDeals;
  FGrid.AddColumn(DColDate, 'Дата', 150, taLeftJustify, gkText);
  FGrid.AddColumn(DColType, 'Тип', 96, taLeftJustify, gkText);
  FGrid.AddColumn(DColCoin, 'Монета', 100, taLeftJustify, gkText);
  FGrid.AddColumn(DColQty, 'Количество', 110, taRightJustify, gkText);
  FGrid.AddColumn(DColPrice, 'Цена сделки', 130, taRightJustify, gkText);
  FGrid.AddColumn(DColAmount, 'Стоимость сделки', 150, taRightJustify, gkText);
  FGrid.AddColumn(DColPnl, 'PNL', 110, taRightJustify, gkBadge);
  FGrid.AddColumn(DColPortfolio, 'Портфель', 130, taLeftJustify, gkText);
  FGrid.SetDefaultSort(DColDate, sdDescending);
  FGrid.ApplyDefaultSort;
end;

procedure TFormMain.InitFilters;
var
  I, Sel: Integer;
begin
  cboPortfolio.Items.Clear;
  cboPortfolio.Items.Add('Все');
  FPortfolios := FApp.ListPortfolios;
  for I := 0 to High(FPortfolios) do
    cboPortfolio.Items.Add(FPortfolios[I].Name);
  Sel := 0;
  if FApp.GetPortfolioID > 0 then
    for I := 0 to High(FPortfolios) do
      if FPortfolios[I].ID = FApp.GetPortfolioID then
      begin
        Sel := I + 1;
        Break;
      end;
  cboPortfolio.ItemIndex := Sel;

  cboBase.Items.Clear;
  cboBase.Items.Add(CalcCurrencies[0]);
  cboBase.Items.Add(CalcCurrencies[1]);
  Sel := cboBase.Items.IndexOf(FApp.GetCalcCurrency);
  if Sel < 0 then
    Sel := cboBase.Items.IndexOf(DefaultCalcCur);
  if Sel < 0 then
    Sel := 0;
  cboBase.ItemIndex := Sel;

  actSmallBalances.Checked := FApp.GetHideSmallBalances;
end;

function TFormMain.SelectedPortfolioID: Int64;
var
  I: Integer;
begin
  I := cboPortfolio.ItemIndex - 1;
  if (I >= 0) and (I < Length(FPortfolios)) then
    Result := FPortfolios[I].ID
  else
    Result := 0;
end;

function TFormMain.CalcCurrency: string;
var
  I: Integer;
begin
  I := cboBase.ItemIndex;
  if (I >= 0) and (I < cboBase.Items.Count) then
    Result := cboBase.Items[I]
  else
    Result := DefaultCalcCur;
end;

function TFormMain.AssetIndexOfCoin(const ACoinID: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  if ACoinID = '' then
    Exit;
  for I := 0 to High(FPositions) do
    if FPositions[I].CoinID = ACoinID then
      Exit(I);
end;

function TFormMain.DealIndexOfOp(AKind: TOpKind; AID: Int64): Integer;
var
  I: Integer;
begin
  Result := -1;
  if AID = 0 then
    Exit;
  for I := 0 to High(FDeals) do
    if (FDeals[I].Kind = AKind) and (FDeals[I].ID = AID) then
      Exit(I);
end;

function TFormMain.FocusedAssetCoin: string;
var
  Row: TGridRow;
begin
  Result := '';
  if FView.Mode <> vmAssets then
    Exit;
  Row := FGrid.FocusedRow;
  if (Row.Item >= 0) and (Row.Item <= High(FPositions)) then
    Result := FPositions[Row.Item].CoinID;
end;

procedure TFormMain.CaptureAssetsState;
begin
  FAssetsState := FGrid.GetState;
  FAssetsFocusCoin := FocusedAssetCoin;
end;

procedure TFormMain.BuildDeals(const ACoinID: string);
var
  PosIdx: Integer;
begin
  FDeals := nil;
  FDealSymbol := '';
  PosIdx := AssetIndexOfCoin(ACoinID);
  if PosIdx < 0 then
    Exit;
  FDealSymbol := UpperCase(FPositions[PosIdx].Symbol);
  FDeals := Copy(FPositions[PosIdx].Ops, 0,
    Length(FPositions[PosIdx].Ops));
end;

procedure TFormMain.OpenSelectedAsset;
var
  Row: TGridRow;
  Coin: string;
begin
  if FView.Mode <> vmAssets then
    Exit;
  Row := FGrid.FocusedRow;
  if (Row.Item < 0) or (Row.Item > High(FPositions)) then
    Exit;
  Coin := FPositions[Row.Item].CoinID;
  CaptureAssetsState;
  FView.OpenCoin(Coin);
  BuildDeals(Coin);
  SetupDealsView;
  FGrid.LoadItems(ViewRowCount);
  if Assigned(FRefresher) then
    FRefresher.RequestCoin(Coin);
  UpdateStatus;
  FGrid.SetFocus;
end;

procedure TFormMain.BackToList;
begin
  if FView.Mode <> vmCoinDeals then
    Exit;
  FView.BackToList;
  RestoreAssetsView(True);
  UpdateStatus;
  FGrid.SetFocus;
end;

procedure TFormMain.RestoreAssetsView(AWithColumns: Boolean);
var
  State: TGridState;
  Index: Integer;
begin
  if AWithColumns then
  begin
    SetupAssetsView;
    FGrid.LoadItems(ViewRowCount);
  end
  else
    FGrid.LoadItems(ViewRowCount);
  State := FAssetsState;
  Index := AssetIndexOfCoin(FAssetsFocusCoin);
  if Index >= 0 then
    State.FocusedItem := Index
  else
    State.FocusedItem := -1;
  FGrid.RestoreState(State);
end;

procedure TFormMain.Reload;
var
  All: TPositionRows;
  Threshold: Double;
  I, Index: Integer;
  Rate: Int64;
  OldMode: TMainViewMode;
  Reason: string;
  DealState: TGridState;
  FocusOp: TOpRow;
  HasDealFocus: Boolean;
begin
  FLastReloadReason := '';
  OldMode := FView.Mode;
  DealState := Default(TGridState);
  HasDealFocus := False;
  FocusOp := Default(TOpRow);
  if OldMode = vmAssets then
    CaptureAssetsState
  else
  begin
    DealState := FGrid.GetState;
    FocusOp := FocusedOp;
    HasDealFocus := FocusOp.ID <> 0;
  end;

  All := FApp.GetPositions(SelectedPortfolioID, DefaultBaseCur);
  FHasDisplayRate := True;
  FDisplayRate := 1;
  if CalcCurrency <> DefaultBaseCur then
  begin
    FHasDisplayRate := FApp.GetFxRate(DefaultBaseCur, CalcCurrency, Rate);
    if FHasDisplayRate then
      FDisplayRate := Rate / ScaleRate;
  end;

  Threshold := FApp.GetSmallBalanceThreshold;
  FPositions := nil;
  for I := 0 to High(All) do
    if (not actSmallBalances.Checked) or (not All[I].HasQuote)
      or (All[I].Value >= Threshold) then
    begin
      SetLength(FPositions, Length(FPositions) + 1);
      FPositions[High(FPositions)] := All[I];
    end;

  FView.Reconcile(FPositions, Reason);
  if FView.Mode = vmCoinDeals then
  begin
    BuildDeals(FView.CoinID);
    FGrid.LoadItems(ViewRowCount);
    if HasDealFocus then
    begin
      Index := DealIndexOfOp(FocusOp.Kind, FocusOp.ID);
      if Index >= 0 then
        DealState.FocusedItem := Index
      else
        DealState.FocusedItem := -1;
    end
    else
      DealState.FocusedItem := -1;
    FGrid.RestoreState(DealState);
    UpdateStatus;
  end
  else
  begin
    RestoreAssetsView(OldMode = vmCoinDeals);
    UpdateStatus;
  end;
  FLastReloadReason := Reason;
  if Reason <> '' then
    Say(Reason);
end;

function TFormMain.FocusedOp: TOpRow;
var
  Row: TGridRow;
begin
  Row := FGrid.FocusedRow;
  if (FView.Mode = vmCoinDeals) and (Row.Sub < 0)
    and (Row.Item >= 0) and (Row.Item <= High(FDeals)) then
    Result := FDeals[Row.Item]
  else
    Result := Default(TOpRow);
end;

procedure TFormMain.NewOp(AKind: TOpKind);
var
  Op: TOpRow;
  Saved: Boolean;
  Coin: string;
begin
  Op := Default(TOpRow);
  Op.Kind := AKind;
  Op.OccurredOn := FormatDateTime('yyyy-mm-dd hh:nn', Now);
  Op.CurID := DefaultBaseCur;
  Op.BaseCurID := DefaultBaseCur;
  Op.Rate := OneRate;
  Op.PortfolioID := SelectedPortfolioID;
  Coin := FView.PrefillCoin(FocusedAssetCoin);
  if Coin <> '' then
    Op.CoinID := Coin;
  if AKind = okBuy then
    Saved := EditBuy(Self, FApp, Op)
  else
    Saved := EditSell(Self, FApp, Op, nil);
  if Saved then
    Reload;
end;

procedure TFormMain.actImportCsvExecute(Sender: TObject);
var
  Dlg: TOpenDialog;
  Path: string;
  Res: TCsvImportResult;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := rsCsvOpenTitle;
    Dlg.Filter := rsCsvFilter;
    Dlg.Options := Dlg.Options + [ofFileMustExist];
    if not Dlg.Execute then
      Exit;
    Path := Dlg.FileName;
  finally
    Dlg.Free;
  end;
  if not RunCsvImportDialog(Self, FApp, Path, Res) then
    Exit;
  ShowCsvImportResult(Self, Res);
  if Res.Outcome = cioDone then
    Reload;
end;

procedure TFormMain.actBuyExecute(Sender: TObject);
begin
  NewOp(okBuy);
end;

procedure TFormMain.actBackExecute(Sender: TObject);
begin
  BackToList;
end;

procedure TFormMain.actSellExecute(Sender: TObject);
begin
  NewOp(okSell);
end;

procedure TFormMain.actEditExecute(Sender: TObject);
var
  Op: TOpRow;
  Picks: TLotPicks;
  S: TSale;
  Saved: Boolean;
begin
  Op := FocusedOp;
  if Op.ID = 0 then
    Exit;
  Picks := nil;
  if Op.Kind = okBuy then
    Saved := EditBuy(Self, FApp, Op)
  else
  begin
    if not FApp.GetSale(Op.ID, S, Picks) then
      Exit;
    Saved := EditSell(Self, FApp, Op, Picks);
  end;
  if Saved then
    Reload;
end;

procedure TFormMain.actDeleteExecute(Sender: TObject);
var
  Op: TOpRow;
begin
  Op := FocusedOp;
  if Op.ID = 0 then
    Exit;
  if not ConfirmDelete(Format(rsConfirmDelete,
      [OpKindName[Op.Kind], Op.CoinID, Op.OccurredOn])) then
    Exit;
  try
    FApp.DeleteOp(Op.Kind, Op.ID);
    Reload;
  except
    on E: EAppError do
      Say(E.Message);
  end;
end;

procedure TFormMain.RefreshExecute(Sender: TObject);
begin
  Reload;
end;

procedure TFormMain.RefreshRatesExecute(Sender: TObject);
var
  Rates: TCurRates;
  Err, Last, UtcDate, Msg: string;
  Curs: TCurRefs;
  I, J: Integer;
  Rate: Int64;
  N: Integer;
begin
  UtcDate := FormatDateTime('yyyy-mm-dd', LocalTimeToUniversal(Now));
  Last := FApp.GetLastFxFetchedAt;
  if (Length(Last) >= 10) and (Copy(Last, 1, 10) = UtcDate) then
  begin
    Say(rsRatesUpToDate);
    Exit;
  end;

  if not NbrbFetchRates(Rates, Err) then
  begin
    Say(Format(rsRatesError, [Err]));
    Exit;
  end;
  Curs := FApp.ListCurrencies;
  N := 0;
  for I := 0 to High(Curs) do
    for J := 0 to High(Curs) do
      if NbrbCrossRate(Rates, Curs[I].ID, Curs[J].ID, Rate) then
      begin
        FApp.SetFxRate(Curs[I].ID, Curs[J].ID, Rate);
        Inc(N);
      end;
  Msg := Format(rsRatesUpdated, [N]);
  Reload;
  Say(Msg);
end;

procedure TFormMain.RefreshQuotesExecute(Sender: TObject);
begin
  if not Assigned(FRefresher) then
    Exit;
  if not FRefresher.RequestFull then
    Say(rsQuotesAlready);
end;

procedure TFormMain.RefreshCoinsExecute(Sender: TObject);
var
  Coins: TCoinRefs;
  Count: Integer;
  Err, Msg: string;
begin
  { Ручное обновление: монеты CoinGecko не ниже порога капитализации,
    автоматически не вызывается. }
  if not CoinGeckoFetchCoins(MinCoinMarketCapUSD, Coins, Err) then
  begin
    Say(Format(rsCoinsError, [Err]));
    Exit;
  end;
  try
    Count := FApp.ImportCoins(Coins);
  except
    on E: Exception do
    begin
      Say(Format(rsCoinsError, [E.Message]));
      Exit;
    end;
  end;
  Msg := Format(rsCoinsImported, [Count]);
  Reload;
  Say(Msg);
end;

procedure TFormMain.QuitExecute(Sender: TObject);
begin
  Close;
end;

procedure TFormMain.NotImplemented(Sender: TObject);
var
  CmdCaption: string;
begin
  CmdCaption := TCustomAction(Sender).Caption;
  Say(Format(rsNotImplemented,
    [StringReplace(CmdCaption, '&', '', [rfReplaceAll])]));
end;

procedure TFormMain.ActionsUpdate(AAction: TBasicAction; var Handled: Boolean);
var
  InDeals: Boolean;
  OnOp: Boolean;
begin
  InDeals := FView.Mode = vmCoinDeals;
  OnOp := FocusedRowIsOp;
  if AAction = actEdit then
    actEdit.Enabled := OnOp
  else if AAction = actDelete then
    actDelete.Enabled := OnOp
  else if AAction = actBack then
    actBack.Enabled := InDeals;
  Handled := True;
end;

procedure TFormMain.GridCompareAssets(Sender: TObject; const A, B: TGridRow;
  ACol: Integer; var AResult: Integer);
var
  CoinA, CoinB: TPositionRow;
  QuoteA, QuoteB: Double;
begin
  CoinA := FPositions[A.Item];
  CoinB := FPositions[B.Item];
  case ACol of
    AColCoin: AResult := CompareText(CoinA.Symbol, CoinB.Symbol);
    AColQty: AResult := CompareValue(CoinA.Qty, CoinB.Qty);
    AColAvgPrice: AResult := CompareValue(CoinA.AvgPrice, CoinB.AvgPrice);
    AColPrice:
      begin
        QuoteA := 0;
        QuoteB := 0;
        if CoinA.HasQuote then
          QuoteA := CoinA.Quote;
        if CoinB.HasQuote then
          QuoteB := CoinB.Quote;
        AResult := CompareValue(QuoteA, QuoteB);
      end;
    AColValue: AResult := CompareValue(CoinA.Value, CoinB.Value);
    AColInvested: AResult := CompareValue(CoinA.Cost, CoinB.Cost);
    AColPnl: AResult := CompareValue(CoinA.PnL, CoinB.PnL);
  else
    AResult := 0;
  end;
end;

procedure TFormMain.GridCompareDeals(Sender: TObject; const A, B: TGridRow;
  ACol: Integer; var AResult: Integer);
var
  OpA, OpB: TOpRow;
begin
  OpA := FDeals[A.Item];
  OpB := FDeals[B.Item];
  case ACol of
    DColDate: AResult := CompareText(OpA.OccurredOn, OpB.OccurredOn);
    DColType: AResult := CompareText(OpKindName[OpA.Kind], OpKindName[OpB.Kind]);
    DColCoin: AResult := CompareText(OpA.CoinID, OpB.CoinID);
    DColQty: AResult := CompareValue(OpA.Qty, OpB.Qty);
    DColPrice: AResult := CompareValue(OpA.Price, OpB.Price);
    DColAmount: AResult := CompareValue(OpA.Amount, OpB.Amount);
    DColPnl: AResult := CompareValue(OpA.PnL, OpB.PnL);
    DColPortfolio: AResult := CompareText(OpA.PortfolioName, OpB.PortfolioName);
  else
    AResult := 0;
  end;
end;

procedure TFormMain.GridGetCellAssets(Sender: TObject; const ARow: TGridRow;
  ACol: Integer; var AText: string; var AStyle: TGridStyle);
var
  Coin: TPositionRow;
begin
  Coin := FPositions[ARow.Item];
  case ACol of
    AColCoin: AText := UpperCase(Coin.Symbol);
    AColQty: AText := FmtQty(Coin.Qty);
    AColAvgPrice:
      if (Coin.Qty > 0) and FHasDisplayRate then
        AText := FmtPriceValue(Coin.AvgPrice * FDisplayRate)
      else
        SetMissingCell(AText, AStyle);
    AColPrice:
      if FHasDisplayRate and Coin.HasQuote then
        AText := FmtPriceValue(Coin.Quote * FDisplayRate)
      else
        SetMissingCell(AText, AStyle);
    AColValue:
      if FHasDisplayRate and Coin.HasQuote then
        AText := FmtMoney(Coin.Value * FDisplayRate)
      else
        SetMissingCell(AText, AStyle);
    AColInvested:
      if FHasDisplayRate then
        AText := FmtMoney(Coin.Cost * FDisplayRate)
      else
        SetMissingCell(AText, AStyle);
    AColPnl:
      if FHasDisplayRate and Coin.HasQuote then
        SetPnlCell(Coin.PnL * FDisplayRate, AText, AStyle)
      else
        SetMissingCell(AText, AStyle);
  end;
end;

procedure TFormMain.GridGetCellDeals(Sender: TObject; const ARow: TGridRow;
  ACol: Integer; var AText: string; var AStyle: TGridStyle);
var
  Op: TOpRow;
begin
  Op := FDeals[ARow.Item];
  case ACol of
    DColDate: AText := Op.OccurredOn;
    DColType: AText := OpKindName[Op.Kind];
    DColCoin: AText := FDealSymbol;
    DColQty: AText := FmtQty(Op.Qty);
    DColPrice: AText := FmtPrice(Op.Price);
    DColAmount:
      if FHasDisplayRate then
        AText := FmtMoney(Op.Amount * FDisplayRate)
      else
        SetMissingCell(AText, AStyle);
    DColPnl:
      if Op.Kind = okSell then
      begin
        if FHasDisplayRate then
          SetPnlCell(Op.PnL * FDisplayRate, AText, AStyle)
        else
          SetMissingCell(AText, AStyle);
      end
      else
      begin
        AText := '';
        AStyle := gsNormal;
      end;
    DColPortfolio: AText := Op.PortfolioName;
  end;
end;

procedure TFormMain.SetPnlCell(AValue: Double; out AText: string;
  out AStyle: TGridStyle);
begin
  AText := FmtPnl(AValue);
  if AValue > 0 then
    AStyle := gsPositive
  else if AValue < 0 then
    AStyle := gsNegative
  else
    AStyle := gsMuted;
end;

procedure TFormMain.SetMissingCell(out AText: string; out AStyle: TGridStyle);
begin
  AText := Dash;
  AStyle := gsMuted;
end;

function TFormMain.DisplayMoney(AValueUSD: Double): string;
begin
  if FHasDisplayRate then
    Result := FmtMoney(AValueUSD * FDisplayRate)
  else
    Result := Dash;
end;

function TFormMain.DisplayPnl(AValueUSD: Double): string;
begin
  if FHasDisplayRate then
    Result := FmtPnl(AValueUSD * FDisplayRate)
  else
    Result := Dash;
end;

function TFormMain.ViewRowCount: Integer;
begin
  if FView.Mode = vmCoinDeals then
    Result := Length(FDeals)
  else
    Result := Length(FPositions);
end;

procedure TFormMain.UpdateStatus;
begin
  if FView.Mode = vmCoinDeals then
    UpdateDealsStatus
  else
    UpdateAssetsStatus;
end;

procedure TFormMain.UpdateDealsStatus;
var
  PosIdx: Integer;
  AnyQuote: Boolean;
  Cost, Value, PnL: Double;
begin
  PosIdx := AssetIndexOfCoin(FView.CoinID);
  Cost := 0;
  Value := 0;
  PnL := 0;
  AnyQuote := False;
  if PosIdx >= 0 then
  begin
    Cost := FPositions[PosIdx].Cost;
    AnyQuote := FPositions[PosIdx].HasQuote;
    Value := FPositions[PosIdx].Value;
    PnL := FPositions[PosIdx].PnL;
  end;
  if AnyQuote then
    sbMain.SimpleText := Format(rsStatusDeals,
      [Length(FDeals), DisplayMoney(Cost), DisplayMoney(Value),
       DisplayPnl(PnL)])
  else
    sbMain.SimpleText := Format(rsStatusDeals,
      [Length(FDeals), DisplayMoney(Cost), Dash, Dash]);
end;

procedure TFormMain.UpdateAssetsStatus;
var
  I: Integer;
  AnyQuote: Boolean;
  Cost, Value, PnL: Double;
begin
  Cost := 0;
  Value := 0;
  PnL := 0;
  AnyQuote := False;
  for I := 0 to High(FPositions) do
  begin
    Cost := Cost + FPositions[I].Cost;
    if FPositions[I].HasQuote then
    begin
      AnyQuote := True;
      Value := Value + FPositions[I].Value;
      PnL := PnL + FPositions[I].PnL;
    end;
  end;
  if (Length(FPositions) > 0) and not AnyQuote then
    sbMain.SimpleText := Format(rsStatusAssets,
      [Length(FPositions), DisplayMoney(Cost), Dash, Dash])
  else
    sbMain.SimpleText := Format(rsStatusAssets,
      [Length(FPositions), DisplayMoney(Cost), DisplayMoney(Value),
       DisplayPnl(PnL)]);
end;

function TFormMain.FocusedRowIsOp: Boolean;
begin
  Result := FocusedOp.ID <> 0;
end;

procedure TFormMain.Say(const Msg: string);
begin
  sbMain.SimpleText := Msg;
end;

procedure TFormMain.StopRefresher;
begin
  if Assigned(FRefresher) then
  begin
    FRefresher.OnDone := nil;
    FRefresher.Free;
    FRefresher := nil;
  end;
end;

procedure TFormMain.StartRefresher;
begin
  StopRefresher;
  if FApp.CurrentPath = '' then
    Exit;
  FRefresher := TQuoteRefresher.Create(FApp.CurrentPath, @CoinGeckoFetchQuotes);
  FRefresher.OnDone := @QuotesDone;
end;

procedure TFormMain.StartupQuotes(Data: PtrInt);
begin
  if Assigned(FRefresher) then
    FRefresher.RequestFull;
end;

procedure TFormMain.QuotesDone(const AResult: TQuoteRefreshResult);
var
  CmdMsg: string;
begin
  if AResult.ErrorText <> '' then
  begin
    Say(Format(rsQuotesFailed, [AResult.ErrorText]));
    Exit;
  end;
  if (AResult.UpdatedCount = 0) and (Length(AResult.MissingCoins) = 0) then
    Exit;
  Reload;
  CmdMsg := Format(rsQuotesUpdatedTime, [FormatDateTime('hh:nn', Now)]);
  if FLastReloadReason <> '' then
    CmdMsg := Format(rsTwoMessages, [CmdMsg, FLastReloadReason]);
  Say(CmdMsg);
end;

procedure TFormMain.OpenFocusedRow;
begin
  if FView.Mode = vmAssets then
    OpenSelectedAsset
  else
    actEdit.Execute;
end;

procedure TFormMain.GridDblClick(Sender: TObject);
begin
  OpenFocusedRow;
end;

procedure TFormMain.GridKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (Shift = []) then
  begin
    OpenFocusedRow;
    Key := 0;
  end;
end;

procedure TFormMain.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) and (Shift = []) and (FView.Mode = vmCoinDeals) then
  begin
    BackToList;
    Key := 0;
  end;
end;

procedure TFormMain.cboBaseChange(Sender: TObject);
begin
  FApp.SetCalcCurrency(CalcCurrency);
  Reload;
end;

procedure TFormMain.cboPortfolioChange(Sender: TObject);
begin
  FApp.SetPortfolioID(SelectedPortfolioID);
  Reload;
end;

procedure TFormMain.actSmallBalancesExecute(Sender: TObject);
begin
  FApp.SetHideSmallBalances(actSmallBalances.Checked);
  Reload;
end;

initialization
  RegisterClasses([TTyButton, TTyComboBox, TTyPanel, TTyLabel, TTyStatusBar]);
end.
