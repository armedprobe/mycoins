unit UIMain;

{$mode objfpc}{$H+}{$codepage utf8}
{ Главная форма: тулбар, грид-карточка позиций, статусбар. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs,
  Menus, ExtCtrls, ActnList, LCLType, Math,
  tyControls.Button, tyControls.ComboBox, tyControls.Panel,
  tyControls.TyLabel, tyControls.StatusBar, tyControls.Controller,
  tyControls.Types, tyControls.CheckBox,
  UINumFmt, UIGrid, UIPalette, UITxEdit,
  CoreTypes, CoreApp, InfraCoinGecko, InfraNbrb;

type
  TFormMain = class(TForm)
    actnList: TActionList;
    actOpenDb: TAction;
    actQuit: TAction;
    actBuy: TAction;
    actSell: TAction;
    actEdit: TAction;
    actDelete: TAction;
    actRefresh: TAction;
    actRefreshRates: TAction;
    actRefreshQuotes: TAction;
    actRefreshCoins: TAction;
    actChangeBase: TAction;
    actChangePortfolio: TAction;
    actAbout: TAction;
    mnuMain: TMainMenu;
    mnuFile: TMenuItem;
    mnuOpenDb: TMenuItem;
    mnuFileSep: TMenuItem;
    mnuQuit: TMenuItem;
    mnuService: TMenuItem;
    mnuRefreshRates: TMenuItem;
    mnuRefreshQuotes: TMenuItem;
    mnuRefreshCoins: TMenuItem;
    mnuServiceSep: TMenuItem;
    mnuRefreshView: TMenuItem;
    mnuHelp: TMenuItem;
    mnuAbout: TMenuItem;
    pnlTop: TTyPanel;
    btnBuy: TTyButton;
    btnSell: TTyButton;
    btnDelete: TTyButton;
    btnRefresh: TTyButton;
    chkSmall: TTyCheckBox;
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
    procedure chkSmallChange(Sender: TObject);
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
    FCurrencies: TCurRefs;
    procedure PlaceOnMonitorAt(const AValue: string);
    procedure CreateGrid;
    procedure InitColumns;
    procedure InitFilters;
    procedure Reload;
    function SelectedPortfolioID: Int64;
    function BaseCurrency: string;
    function DefaultPortfolioID: Int64;
    function FocusedOp: TOpRow;
    procedure NewOp(AKind: TOpKind);
    procedure SetPnlCell(AValue: Double; out AText: string;
      out AStyle: TGridStyle);
    procedure SetMissingCell(out AText: string; out AStyle: TGridStyle);
    function FocusedRowIsOp: Boolean;
    procedure Say(const Msg: string);
    procedure UpdateStatus;
  public
  end;

const
  ColTitle = 0;
  ColQty = 1;
  ColPrice = 2;
  ColValue = 3;
  ColInvested = 4;
  ColPnl = 5;

  Dash = '—';

var
  FormMain: TFormMain;

implementation

const
  OpKindName: array [TOpKind] of string = ('Покупка', 'Продажа');

{$R *.lfm}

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
      '--monitor-at: ожидается X,Y, получено "%s"', [AValue]);
  Mon := Screen.MonitorFromPoint(P, mdNull);
  if Mon = nil then
    raise EArgumentException.CreateFmt(
      '--monitor-at: точка %d,%d вне мониторов', [P.X, P.Y]);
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
  FGrid.AddColumn(ColTitle, 'Монета / операция', 190, taLeftJustify, gkText);
  FGrid.AddColumn(ColQty, 'Количество', 110, taRightJustify, gkText);
  FGrid.AddColumn(ColPrice, 'Цена', 95, taRightJustify, gkText);
  FGrid.AddColumn(ColValue, 'Стоимость', 95, taRightJustify, gkText);
  FGrid.AddColumn(ColInvested, 'Инвестировано', 110, taRightJustify, gkText);
  FGrid.AddColumn(ColPnl, 'PNL', 110, taRightJustify, gkBadge);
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
  FCurrencies := FApp.ListCurrencies;
  for I := 0 to High(FCurrencies) do
    cboBase.Items.Add(FCurrencies[I].ID);
  Sel := cboBase.Items.IndexOf(FApp.GetVsCurrency);
  if Sel < 0 then
    Sel := cboBase.Items.IndexOf(DefaultVsCurrency);
  if Sel < 0 then
    Sel := 0;
  cboBase.ItemIndex := Sel;

  chkSmall.Checked := False;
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

function TFormMain.BaseCurrency: string;
var
  I: Integer;
begin
  I := cboBase.ItemIndex;
  if (I >= 0) and (I < cboBase.Items.Count) then
    Result := cboBase.Items[I]
  else
    Result := DefaultVsCurrency;
end;

function TFormMain.DefaultPortfolioID: Int64;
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
begin
  All := FApp.GetPositions(SelectedPortfolioID, BaseCurrency);
  Threshold := FApp.GetSmallBalanceThreshold;
  FPositions := nil;
  for I := 0 to High(All) do
    if (not chkSmall.Checked) or (not All[I].HasQuote)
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
begin
  Op := Default(TOpRow);
  Op.Kind := AKind;
  Op.OccurredOn := FormatDateTime('yyyy-mm-dd hh:nn', Now);
  Op.CurID := BaseCurrency;
  Op.BaseCurID := BaseCurrency;
  Op.Rate := OneRate;
  if EditTransaction(Self, FApp, Op, nil, DefaultPortfolioID, BaseCurrency) then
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
begin
  Op := FocusedOp;
  if Op.ID = 0 then
    Exit;
  Picks := nil;
  if Op.Kind = okSell then
    if FApp.GetSale(Op.ID, S, Picks) then
      { Op уже содержит поля; Picks — текущие списания. }
    else
      Exit;
  if EditTransaction(Self, FApp, Op, Picks, DefaultPortfolioID, BaseCurrency) then
    Reload;
end;

procedure TFormMain.actDeleteExecute(Sender: TObject);
var
  Op: TOpRow;
begin
  Op := FocusedOp;
  if Op.ID = 0 then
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
  Err: string;
  I, J: Integer;
  Rate: Int64;
  N: Integer;
begin
  if not NbrbFetchRates(Rates, Err) then
  begin
    Say(Format('Курсы: %s', [Err]));
    Exit;
  end;
  N := 0;
  for I := 0 to High(FCurrencies) do
    for J := 0 to High(FCurrencies) do
      if NbrbCrossRate(Rates, FCurrencies[I].ID, FCurrencies[J].ID, Rate) then
      begin
        FApp.SetFxRate(FCurrencies[I].ID, FCurrencies[J].ID, Rate);
        Inc(N);
      end;
  Say(Format('Курсы обновлены: %d пар', [N]));
end;

procedure TFormMain.RefreshQuotesExecute(Sender: TObject);
var
  I: Integer;
  Price: Int64;
  Err: string;
  N: Integer;
begin
  N := 0;
  for I := 0 to High(FPositions) do
    if CoinGeckoFetchPrice(FPositions[I].CoinID, BaseCurrency, Price, Err) then
    begin
      FApp.SetQuote(FPositions[I].CoinID, BaseCurrency, Price);
      Inc(N);
    end;
  if Err <> '' then
    Say(Format('Котировки: %d обновлено (%s)', [N, Err]))
  else
    Say(Format('Котировки обновлены: %d', [N]));
  Reload;
end;

procedure TFormMain.RefreshCoinsExecute(Sender: TObject);
var
  Coins: TCoinRefs;
  Err: string;
begin
  if not CoinGeckoFetchCoins(Coins, Err) then
  begin
    Say(Format('Список монет: %s', [Err]));
    Exit;
  end;
  FApp.ImportCoins(Coins);
  Say(Format('Список монет импортирован: %d', [Length(Coins)]));
  Reload;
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
  Say(Format('Ещё не реализовано: %s',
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
      ColTitle: AResult := CompareText(CoinA.Name, CoinB.Name);
      ColQty: AResult := CompareValue(CoinA.Qty, CoinB.Qty);
      ColPrice: AResult := CompareValue(CoinA.AvgPrice, CoinB.AvgPrice);
      ColValue: AResult := CompareValue(CoinA.Value, CoinB.Value);
      ColInvested: AResult := CompareValue(CoinA.Cost, CoinB.Cost);
      ColPnl: AResult := CompareValue(CoinA.PnL, CoinB.PnL);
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
    ColQty: AResult := CompareValue(OpA.Qty, OpB.Qty);
    ColPrice: AResult := CompareValue(OpA.Price, OpB.Price);
    ColValue: AResult := CompareValue(OpA.Amount, OpB.Amount);
    ColInvested: AResult := CompareValue(OpA.Amount, OpB.Amount);
    ColPnl: AResult := CompareValue(OpA.PnL, OpB.PnL);
  end;
end;

procedure TFormMain.GridGetCell(Sender: TObject; const ARow: TGridRow;
  ACol: Integer; var AText: string; var AStyle: TGridStyle);
var
  Coin: TPositionRow;
  Op: TOpRow;
  Title: string;
begin
  Coin := FPositions[ARow.Item];
  if ARow.Sub < 0 then
  begin
    case ACol of
      ColTitle: AText := Coin.Name + '   ' + UpperCase(Coin.Symbol);
      ColQty: AText := FmtQty(Coin.Qty);
      ColPrice: AText := FmtMoney(Coin.AvgPrice);
      ColValue:
        if Coin.HasQuote then
          AText := FmtMoney(Coin.Value)
        else
          SetMissingCell(AText, AStyle);
      ColInvested: AText := FmtMoney(Coin.Cost);
      ColPnl:
        if Coin.HasQuote then
          SetPnlCell(Coin.PnL, AText, AStyle)
        else
          SetMissingCell(AText, AStyle);
    end;
    Exit;
  end;

  Op := Coin.Ops[ARow.Sub];
  case ACol of
    ColTitle:
      begin
        Title := Op.OccurredOn + '   ' + OpKindName[Op.Kind];
        if SelectedPortfolioID = 0 then
          Title := Op.PortfolioName + '  ' + Title;
        AText := Title;
      end;
    ColQty: AText := FmtQty(Op.Qty);
    ColPrice: AText := FmtPrice(Op.Price);
    ColValue: AText := FmtMoney(Op.Amount);
    ColInvested:
      if Op.Kind = okBuy then
        AText := FmtMoney(Op.Amount)
      else
        SetMissingCell(AText, AStyle);
    ColPnl:
      if Op.Kind = okSell then
        SetPnlCell(Op.PnL, AText, AStyle)
      else
        SetMissingCell(AText, AStyle);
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
  sbMain.SimpleText := Format('Позиций %d · Вложено %s · Стоимость %s · P&L %s',
    [Length(FPositions), FmtMoney(Cost), FmtMoney(Value), FmtPnl(PnL)]);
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
  FApp.SetVsCurrency(BaseCurrency);
  Reload;
end;

procedure TFormMain.cboPortfolioChange(Sender: TObject);
begin
  FApp.SetPortfolioID(SelectedPortfolioID);
  Reload;
end;

procedure TFormMain.chkSmallChange(Sender: TObject);
begin
  Reload;
end;

initialization
  RegisterClasses([TTyButton, TTyComboBox, TTyPanel, TTyLabel, TTyStatusBar,
    TTyCheckBox]);
end.
