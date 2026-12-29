unit UIMain;

{$mode objfpc}{$H+}{$codepage utf8}
{ Главная форма: тулбар, грид-карточка позиций, статусбар. }

interface

uses
  Classes, SysUtils, DateUtils, Forms, Controls, Graphics, Dialogs,
  Menus, ExtCtrls, ActnList, LCLType, Math,
  tyControls.Button, tyControls.ComboBox, tyControls.Panel,
  tyControls.TyLabel, tyControls.StatusBar, tyControls.Controller,
  tyControls.Types, tyControls.Dialogs,
  UINumFmt, UIGrid, UIBuyForm, UISellForm, UICsvImportForm,
  UICsvImportResult,
  CoreTypes, CoreApp, CoreCoinList, CoreCsvImport, InfraCoinGecko, InfraNbrb;

type
  TFormMain = class(TForm)
    actnList: TActionList;
    actOpenDb: TAction;
    actImportCsv: TAction;
    actQuit: TAction;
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
    procedure FormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure ActionsUpdate(AAction: TBasicAction; var Handled: Boolean);
    procedure NotImplemented(Sender: TObject);
    procedure actEditExecute(Sender: TObject);
    procedure actImportCsvExecute(Sender: TObject);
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
    procedure GridGetSubCount(Sender: TObject; AItem: Integer; var ACount: Integer);
    procedure GridGetCell(Sender: TObject; const ARow: TGridRow; ACol: Integer;
      var AText: string; var AStyle: TGridStyle);
    procedure GridCompare(Sender: TObject; const A, B: TGridRow; ACol: Integer;
      var AResult: Integer);
    procedure GridDblClick(Sender: TObject);
    procedure GridKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  private
    FApp: TCoreApp;
    FGrid: TGridCard;
    FPositions: TPositionRows;
    FPortfolios: TPortfolios;
    FDisplayRate: Double;
    FHasDisplayRate: Boolean;
    procedure PlaceOnMonitorAt(const AValue: string);
    procedure CreateGrid;
    procedure InitColumns;
    procedure InitFilters;
    procedure Reload;
    function SelectedPortfolioID: Int64;
    function CalcCurrency: string;
    function ResolveDefaultPortfolioID: Int64;
    function FocusedOp: TOpRow;
    procedure NewOp(AKind: TOpKind);
    procedure SetPnlCell(AValue: Double; out AText: string;
      out AStyle: TGridStyle);
    procedure SetMissingCell(out AText: string; out AStyle: TGridStyle);
    function DisplayMoney(AValueUSD: Double): string;
    function DisplayPnl(AValueUSD: Double): string;
    function FocusedRowIsOp: Boolean;
    procedure Say(const Msg: string);
    procedure UpdateStatus;
  public
  end;

const
  ColTitle = 0;
  ColType = 1;
  ColQty = 2;
  ColPrice = 3;
  ColValue = 4;
  ColInvested = 5;
  ColPnl = 6;
  ColPortfolio = 7;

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
  rsQuotesPartial = 'Котировки: %d обновлено, %d не обновлено (%s)';
  rsQuotesNoData = 'нет данных';
  rsQuotesUpdated = 'Котировки обновлены: %d';
  rsCoinsError = 'Загрузка монет: %s';
  rsCoinsImported = 'Загружено монет: %d';
  rsNotImplemented = 'Ещё не реализовано: %s';
  rsStatusSummary = 'Позиций %d · Вложено %s · Стоимость %s · P&L %s';
  rsConfirmDelete = 'Удалить %s %s от %s?';
  rsConfirmTitle = 'Подтверждение';
  rsYes = 'Да';
  rsNo = 'Нет';
  rsMonitorAtFormat = '--monitor-at: ожидается X,Y, получено "%s"';
  rsMonitorAtOutside = '--monitor-at: точка %d,%d вне мониторов';
  rsCsvOpenTitle = 'Выбор CSV-файла';
  rsCsvFilter = 'CSV-файлы (*.csv)|*.csv';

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
var
  DBPath, Dir: string;
begin
  TyDefaultController.StyleOverride :=
    'TyButton.success { background: var(--success); color: #FFFFFF; border-color: var(--success); }' + LineEnding +
    'TyButton.success:hover { background: lighten(var(--success), 8%); }' + LineEnding +
    'TyButton.success:active { background: darken(var(--success), 8%); }' + LineEnding +
    'TyListBox { border-radius: 0px; }';
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--form-bg', TyRGB(244, 245, 247)));

  FApp := TCoreApp.Create;
  DBPath := Application.GetOptionValue('db');
  if DBPath = '' then
  begin
    Dir := GetAppConfigDir(False);
    if not DirectoryExists(Dir) then
      CreateDir(Dir);
    DBPath := Dir + 'mycoins.db';
  end;
  FApp.Open(DBPath);

  if Application.HasOption('monitor-at') then
    PlaceOnMonitorAt(Application.GetOptionValue('monitor-at'));

  CreateGrid;
  InitColumns;
  InitFilters;
  Reload;
  ActiveControl := FGrid;
end;

procedure TFormMain.FormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  FApp.Close;
  FApp.Free;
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
  FGrid.OnGetSubCount := @GridGetSubCount;
  FGrid.OnGetCell := @GridGetCell;
  FGrid.OnCompare := @GridCompare;
  FGrid.OnDblClick := @GridDblClick;
  FGrid.OnKeyDown := @GridKeyDown;
end;

procedure TFormMain.InitColumns;
begin
  FGrid.AddColumn(ColTitle, 'Монета / сделка', 190, taLeftJustify, gkText);
  FGrid.AddColumn(ColType, 'Тип', 96, taLeftJustify, gkText);
  FGrid.AddColumn(ColQty, 'Количество', 110, taRightJustify, gkText);
  FGrid.AddColumn(ColPrice, 'Цена', 120, taRightJustify, gkText);
  FGrid.AddColumn(ColValue, 'Стоимость', 120, taRightJustify, gkText);
  FGrid.AddColumn(ColInvested, 'Инвестировано', 140, taRightJustify, gkText);
  FGrid.AddColumn(ColPnl, 'PNL', 110, taRightJustify, gkBadge);
  FGrid.AddColumn(ColPortfolio, 'Портфель', 120, taLeftJustify, gkText);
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

function TFormMain.ResolveDefaultPortfolioID: Int64;
begin
  Result := SelectedPortfolioID;
  if Result = 0 then
    Result := FApp.DefaultPortfolioID;
end;

procedure TFormMain.Reload;
var
  All: TPositionRows;
  Threshold: Double;
  I: Integer;
  Rate: Int64;
begin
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
  FGrid.LoadItems(Length(FPositions));
  UpdateStatus;
end;

function TFormMain.FocusedOp: TOpRow;
var
  Row: TGridRow;
begin
  Row := FGrid.FocusedRow;
  if Row.Sub >= 0 then
    Result := FPositions[Row.Item].Ops[Row.Sub]
  else
    Result := Default(TOpRow);
end;

procedure TFormMain.NewOp(AKind: TOpKind);
var
  Op: TOpRow;
  Saved: Boolean;
begin
  Op := Default(TOpRow);
  Op.Kind := AKind;
  Op.OccurredOn := FormatDateTime('yyyy-mm-dd hh:nn', Now);
  Op.CurID := DefaultBaseCur;
  Op.BaseCurID := DefaultBaseCur;
  Op.Rate := OneRate;
  if AKind = okBuy then
    Saved := EditBuy(Self, FApp, Op, ResolveDefaultPortfolioID)
  else
    Saved := EditSell(Self, FApp, Op, nil, ResolveDefaultPortfolioID);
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
    Saved := EditBuy(Self, FApp, Op, ResolveDefaultPortfolioID)
  else
  begin
    if not FApp.GetSale(Op.ID, S, Picks) then
      Exit;
    Saved := EditSell(Self, FApp, Op, Picks, ResolveDefaultPortfolioID);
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
var
  I: Integer;
  Price: Int64;
  Err, FirstErr, Msg: string;
  N, Failed: Integer;
begin
  N := 0;
  Failed := 0;
  FirstErr := '';
  for I := 0 to High(FPositions) do
  begin
    Err := '';
    if CoinGeckoFetchPrice(FPositions[I].CoinID, DefaultBaseCur, Price, Err) then
    begin
      FApp.SetQuote(FPositions[I].CoinID, DefaultBaseCur, Price);
      Inc(N);
    end
    else
    begin
      Inc(Failed);
      if (Err <> '') and (FirstErr = '') then
        FirstErr := Err;
    end;
  end;
  if Failed > 0 then
  begin
    if FirstErr = '' then
      FirstErr := rsQuotesNoData;
    Msg := Format(rsQuotesPartial, [N, Failed, FirstErr]);
  end
  else
    Msg := Format(rsQuotesUpdated, [N]);
  Reload;
  Say(Msg);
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
  OnOp: Boolean;
begin
  OnOp := FocusedRowIsOp;
  if AAction = actEdit then
    actEdit.Enabled := OnOp
  else if AAction = actDelete then
    actDelete.Enabled := OnOp;
  Handled := True;
end;

procedure TFormMain.GridGetSubCount(Sender: TObject; AItem: Integer;
  var ACount: Integer);
begin
  ACount := Length(FPositions[AItem].Ops);
end;

procedure TFormMain.GridCompare(Sender: TObject; const A, B: TGridRow;
  ACol: Integer; var AResult: Integer);
var
  CoinA, CoinB: TPositionRow;
  OpA, OpB: TOpRow;
begin
  if A.Sub < 0 then
  begin
    CoinA := FPositions[A.Item];
    CoinB := FPositions[B.Item];
    case ACol of
      ColTitle: AResult := CompareText(CoinA.Symbol, CoinB.Symbol);
      ColType: AResult := 0;
      ColQty: AResult := CompareValue(CoinA.Qty, CoinB.Qty);
      ColPrice: AResult := CompareValue(CoinA.AvgPrice, CoinB.AvgPrice);
      ColValue: AResult := CompareValue(CoinA.Value, CoinB.Value);
      ColInvested: AResult := CompareValue(CoinA.Cost, CoinB.Cost);
      ColPnl: AResult := CompareValue(CoinA.PnL, CoinB.PnL);
      ColPortfolio: AResult := 0;
    end;
    Exit;
  end;

  OpA := FPositions[A.Item].Ops[A.Sub];
  OpB := FPositions[B.Item].Ops[B.Sub];
  case ACol of
    ColTitle:
      begin
        AResult := CompareText(OpA.OccurredOn, OpB.OccurredOn);
        if AResult = 0 then
          AResult := CompareValue(Ord(OpA.Kind), Ord(OpB.Kind));
      end;
    ColType: AResult := CompareText(OpKindName[OpA.Kind], OpKindName[OpB.Kind]);
    ColQty: AResult := CompareValue(OpA.Qty, OpB.Qty);
    ColPrice: AResult := CompareValue(OpA.Price, OpB.Price);
    ColValue: AResult := CompareValue(OpA.Amount, OpB.Amount);
    ColInvested: AResult := CompareValue(OpA.Amount, OpB.Amount);
    ColPnl: AResult := CompareValue(OpA.PnL, OpB.PnL);
    ColPortfolio: AResult := CompareText(OpA.PortfolioName, OpB.PortfolioName);
  end;
end;

procedure TFormMain.GridGetCell(Sender: TObject; const ARow: TGridRow;
  ACol: Integer; var AText: string; var AStyle: TGridStyle);
var
  Coin: TPositionRow;
  Op: TOpRow;
begin
  Coin := FPositions[ARow.Item];
  if ARow.Sub < 0 then
  begin
    case ACol of
      ColTitle: AText := UpperCase(Coin.Symbol);
      ColType: AText := '';
      ColQty: AText := FmtQty(Coin.Qty);
      ColPrice:
        if FHasDisplayRate then
          AText := FmtMoney(Coin.AvgPrice * FDisplayRate)
        else
          SetMissingCell(AText, AStyle);
      ColValue:
        if FHasDisplayRate and Coin.HasQuote then
          AText := FmtMoney(Coin.Value * FDisplayRate)
        else
          SetMissingCell(AText, AStyle);
      ColInvested:
        if FHasDisplayRate then
          AText := FmtMoney(Coin.Cost * FDisplayRate)
        else
          SetMissingCell(AText, AStyle);
      ColPnl:
        if FHasDisplayRate and Coin.HasQuote then
          SetPnlCell(Coin.PnL * FDisplayRate, AText, AStyle)
        else
          SetMissingCell(AText, AStyle);
      ColPortfolio: AText := '';
    end;
    Exit;
  end;

  Op := Coin.Ops[ARow.Sub];
  case ACol of
    ColTitle:
      begin
        AText := Op.OccurredOn;
      end;
    ColType: AText := OpKindName[Op.Kind];
    ColQty: AText := FmtQty(Op.Qty);
    ColPrice: AText := FmtPrice(Op.Price);
    ColValue:
      if FHasDisplayRate then
        AText := FmtMoney(Op.Amount * FDisplayRate)
      else
        SetMissingCell(AText, AStyle);
    ColInvested:
      if Op.Kind = okBuy then
      begin
        if FHasDisplayRate then
          AText := FmtMoney(Op.Amount * FDisplayRate)
        else
          SetMissingCell(AText, AStyle);
      end
      else
        SetMissingCell(AText, AStyle);
    ColPnl:
      if Op.Kind = okSell then
      begin
        if FHasDisplayRate then
          SetPnlCell(Op.PnL * FDisplayRate, AText, AStyle)
        else
          SetMissingCell(AText, AStyle);
      end
      else
        SetMissingCell(AText, AStyle);
    ColPortfolio: AText := Op.PortfolioName;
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

procedure TFormMain.UpdateStatus;
var
  I: Integer;
  Cost, Value, PnL: Double;
begin
  Cost := 0;
  Value := 0;
  PnL := 0;
  for I := 0 to High(FPositions) do
  begin
    Cost := Cost + FPositions[I].Cost;
    if FPositions[I].HasQuote then
    begin
      Value := Value + FPositions[I].Value;
      PnL := PnL + FPositions[I].PnL;
    end;
  end;
  sbMain.SimpleText := Format(rsStatusSummary,
    [Length(FPositions), DisplayMoney(Cost), DisplayMoney(Value), DisplayPnl(PnL)]);
end;

function TFormMain.FocusedRowIsOp: Boolean;
begin
  Result := FGrid.FocusedRow.Sub >= 0;
end;

procedure TFormMain.Say(const Msg: string);
begin
  sbMain.SimpleText := Msg;
end;

procedure TFormMain.GridDblClick(Sender: TObject);
begin
  actEdit.Execute;
end;

procedure TFormMain.GridKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (Shift = []) then
  begin
    actEdit.Execute;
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
