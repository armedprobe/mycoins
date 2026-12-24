unit UISellForm;

{$mode objfpc}{$H+}{$codepage utf8}

{ Независимая форма продажи (spec/3-user-story.md §3.2-3.4, spec/6-ui-forms.md §6.3.2).
  Без переключателя типа. Базовая валюта учёта — usd. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls,
  tyControls.Button, tyControls.Edit, tyControls.ComboBox,
  tyControls.DateTimePicker, tyControls.Panel, tyControls.TyLabel,
  tyControls.StatusBar, tyControls.Controller, tyControls.Types, tyControls.ListBox,
  tyControls.ScrollBar, tyControls.CheckBox,
  CoreTypes, CoreApp, UINumFmt, UIPalette, UILotList;

type
  TFormSell = class(TForm)
    pnlButtons: TTyPanel;
    btnOk: TTyButton;
    btnCancel: TTyButton;
    sbError: TTyStatusBar;
    pnlBody: TTyPanel;
    rowPortfolio: TTyPanel;
    lblPortfolio: TTyLabel;
    cboPortfolio: TTyComboBox;
    rowDate: TTyPanel;
    lblDate: TTyLabel;
    dtDate: TTyDateTimePicker;
    dtTime: TTyDateTimePicker;
    rowCoin: TTyPanel;
    lblCoin: TTyLabel;
    cboCoin: TTyComboBox;
    rowQty: TTyPanel;
    lblQty: TTyLabel;
    edtQty: TTyEdit;
    rowPrice: TTyPanel;
    lblPrice: TTyLabel;
    edtPrice: TTyEdit;
    btnMarket: TTyButton;
    rowCur: TTyPanel;
    lblCur: TTyLabel;
    cboCur: TTyComboBox;
    edtRate: TTyEdit;
    rowTotal: TTyPanel;
    lblTotal: TTyLabel;
    lblTotalValue: TTyLabel;
    rowFee: TTyPanel;
    lblFee: TTyLabel;
    edtFee: TTyEdit;
    rowNote: TTyPanel;
    lblNote: TTyLabel;
    edtNote: TTyEdit;
    pnlLots: TTyPanel;
    lblLots: TTyLabel;
    pnlLotList: TTyPanel;
    lblLotsSum: TTyLabel;
    {$warn 5024 off}
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure btnOkClick(Sender: TObject);
    procedure ComboDropDown(Sender: TObject);
    procedure cboCoinChange(Sender: TObject);
    procedure cboPortfolioChange(Sender: TObject);
    procedure dtDateChange(Sender: TObject);
    procedure edtQtyChange(Sender: TObject);
    procedure edtPriceChange(Sender: TObject);
    procedure cboCurChange(Sender: TObject);
    procedure btnMarketClick(Sender: TObject);
    procedure LotListChanged(Sender: TObject);
  private
    FApp: TCoreApp;
    FPortfolios: TPortfolios;
    FCurrencies: TCurRefs;
    FDefaultPortfolioID: Int64;
    FEditID: Int64;
    FLoading: Boolean;
    FLotList: TLotListEditor;
    FCoinIDs: TStringList;
    FCoins: TCoinRefs;
    procedure SelectItem(ACbo: TTyComboBox; const AValue: string);
    function SelectedText(ACbo: TTyComboBox): string;
    function SelectedPortfolioID: Int64;
    function SelectedCur: string;
    function SelectedCoin: string;
    procedure ShowErrors(const AMsg: string; AFocus: TWinControl);
    procedure RefreshTotal;
    procedure LoadLots(const APicks: TLotPicks; AInitFifo: Boolean);
    procedure RefreshLots;
    procedure UpdateLotsSum;
    procedure SetData(const AOp: TOpRow; const APicks: TLotPicks);
    procedure PrefillRate;
    function Validate(var AOp: TOpRow; var APicks: TLotPicks): Boolean;
    procedure PopulateCoins(const ACoins: TCoinRefs);
    function ResolveCoin(const AText: string; out AID: string): Boolean;
    procedure SetCoinTextByID(const AID: string);
  public
  end;

function EditSell(AOwner: TComponent; AApp: TCoreApp; var AOp: TOpRow;
  const APicks: TLotPicks; const ADefaultPortfolioID: Int64): Boolean;

implementation

resourcestring
  rsCheckPrefix    = 'Проверьте: %s';
  rsNeedCoinAndCur = 'Укажите монету и валюту';
  rsNoQuoteFor     = 'Нет котировки для %s/%s';
  rsLotsSumFmt     = 'К списанию: %s из %s';
  rsErrDate        = 'дата';
  rsErrTime        = 'время';
  rsErrPortfolio   = 'портфель';
  rsErrCoin        = 'монета';
  rsErrQty         = 'количество';
  rsErrPrice       = 'цена';
  rsErrCur         = 'валюта';
  rsErrRate        = 'курс';
  rsErrBaseRate    = 'курс для базовой валюты usd';
  rsErrFee         = 'комиссия';
  rsErrLotsSum     = 'сумма списаний ≠ количеству';

{$R *.lfm}

function EditSell(AOwner: TComponent; AApp: TCoreApp; var AOp: TOpRow;
  const APicks: TLotPicks; const ADefaultPortfolioID: Int64): Boolean;
var
  Dlg: TFormSell;
begin
  Dlg := TFormSell.Create(AOwner);
  try
    Dlg.FApp := AApp;
    Dlg.FDefaultPortfolioID := ADefaultPortfolioID;
    Dlg.FPortfolios := AApp.ListPortfolios;
    Dlg.FCurrencies := AApp.ListCurrencies;
    Dlg.SetData(AOp, APicks);
    Result := Dlg.ShowModal = mrOk;
  finally
    Dlg.Free;
  end;
end;

{ TFormSell }

procedure TFormSell.FormCreate(Sender: TObject);
begin
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--surface', TyRGB(255, 255, 255)));
  sbError.Font.Color := clDataNegative;
  sbError.SimpleText := '';
  FCoinIDs := TStringList.Create;
  FLoading := True;
  FLotList := TLotListEditor.Create(Self);
  FLotList.Parent := pnlLotList;
  FLotList.Align := alClient;
  FLotList.OnChanged := @LotListChanged;
  FLoading := False;
end;

procedure TFormSell.FormDestroy(Sender: TObject);
begin
  FCoinIDs.Free;
end;

procedure TFormSell.FormShow(Sender: TObject);
begin
  ActiveControl := cboPortfolio;
end;

procedure TFormSell.SelectItem(ACbo: TTyComboBox; const AValue: string);
var
  I: Integer;
begin
  I := ACbo.Items.IndexOf(AValue);
  if (I < 0) and (ACbo.Items.Count > 0) then
    I := 0;
  ACbo.ItemIndex := I;
end;

function TFormSell.SelectedText(ACbo: TTyComboBox): string;
begin
  if (ACbo.ItemIndex >= 0) and (ACbo.ItemIndex < ACbo.Items.Count) then
    Result := ACbo.Items[ACbo.ItemIndex]
  else
    Result := '';
end;

function TFormSell.SelectedPortfolioID: Int64;
var
  I: Integer;
begin
  I := cboPortfolio.ItemIndex;
  if (I >= 0) and (I < Length(FPortfolios)) then
    Result := FPortfolios[I].ID
  else
    Result := 0;
end;

function TFormSell.SelectedCur: string;
begin
  Result := SelectedText(cboCur);
end;

function TFormSell.SelectedCoin: string;
var
  I: Integer;
  S: string;
begin
  I := cboCoin.ItemIndex;
  if (I >= 0) and (I < FCoinIDs.Count) then
    Result := FCoinIDs[I]
  else
  begin
    S := Trim(cboCoin.Text);
    if not ResolveCoin(S, Result) then
      Result := '';
  end;
end;

procedure TFormSell.PopulateCoins(const ACoins: TCoinRefs);
var
  Order: array of Integer;
  I, J, Tmp: Integer;
begin
  cboCoin.Items.Clear;
  FCoinIDs.Clear;
  Order := nil;
  SetLength(Order, Length(ACoins));
  for I := 0 to High(ACoins) do
    Order[I] := I;
  { Сортировка по тикеру без учёта регистра; тикеры уникальны. }
  for I := 1 to High(Order) do
  begin
    Tmp := Order[I];
    J := I - 1;
    while (J >= 0) and (CompareText(ACoins[Order[J]].Symbol,
      ACoins[Tmp].Symbol) > 0) do
    begin
      Order[J + 1] := Order[J];
      Dec(J);
    end;
    Order[J + 1] := Tmp;
  end;
  for I := 0 to High(Order) do
  begin
    cboCoin.Items.Add(UpperCase(ACoins[Order[I]].Symbol));
    FCoinIDs.Add(ACoins[Order[I]].ID);
  end;
end;

function TFormSell.ResolveCoin(const AText: string; out AID: string): Boolean;
var
  I, SymHits: Integer;
  L, SymHit: string;
begin
  Result := False;
  L := LowerCase(Trim(AText));
  if L = '' then
    Exit;
  for I := 0 to High(FCoins) do
    if LowerCase(FCoins[I].ID) = L then
    begin
      AID := FCoins[I].ID;
      Exit(True);
    end;
  for I := 0 to High(FCoins) do
    if LowerCase(FCoins[I].Name) = L then
    begin
      AID := FCoins[I].ID;
      Exit(True);
    end;
  SymHits := 0;
  for I := 0 to High(FCoins) do
    if LowerCase(FCoins[I].Symbol) = L then
    begin
      Inc(SymHits);
      SymHit := FCoins[I].ID;
    end;
  if SymHits = 1 then
  begin
    AID := SymHit;
    Result := True;
  end;
end;

procedure TFormSell.SetCoinTextByID(const AID: string);
var
  I: Integer;
begin
  I := FCoinIDs.IndexOf(AID);
  if I >= 0 then
    cboCoin.ItemIndex := I
  else
  begin
    cboCoin.ItemIndex := -1;
    cboCoin.Text := AID;
  end;
end;

procedure TFormSell.ShowErrors(const AMsg: string; AFocus: TWinControl);
begin
  sbError.SimpleText := AMsg;
  if AFocus <> nil then
    AFocus.SetFocus;
end;

procedure TFormSell.RefreshTotal;
var
  Qty, Price: Int64;
begin
  if ParseScaled(edtQty.Text, 8, Qty) and (Qty > 0)
    and ParseScaled(edtPrice.Text, 8, Price) and (Price >= 0) then
    lblTotalValue.Caption := FmtMoney((Qty / ScaleQty) * (Price / ScalePrice))
  else
    lblTotalValue.Caption := '—';
end;

procedure TFormSell.PrefillRate;
var
  Cur: string;
  Rate: Int64;
begin
  Cur := SelectedCur;
  if Cur = '' then
    Exit;
  if Cur = DefaultBaseCur then
    edtRate.Text := FmtRate(OneRate)
  else if FApp.GetFxRate(Cur, DefaultBaseCur, Rate) then
    edtRate.Text := FmtRate(Rate)
  else
    edtRate.Text := '';
end;

procedure TFormSell.SetData(const AOp: TOpRow; const APicks: TLotPicks);
var
  I: Integer;
  Portfolio: string;
  DateS, TimeS: string;
  D, T: TDateTime;
  Cur: string;
begin
  FLoading := True;
  try
    FEditID := AOp.ID;

    cboPortfolio.Items.Clear;
    for I := 0 to High(FPortfolios) do
      cboPortfolio.Items.Add(FPortfolios[I].Name);
    Portfolio := AOp.PortfolioName;
    if (Portfolio = '') and (AOp.PortfolioID > 0) then
      for I := 0 to High(FPortfolios) do
        if FPortfolios[I].ID = AOp.PortfolioID then
        begin
          Portfolio := FPortfolios[I].Name;
          Break;
        end;
    if Portfolio = '' then
    begin
      if FDefaultPortfolioID > 0 then
        for I := 0 to High(FPortfolios) do
          if FPortfolios[I].ID = FDefaultPortfolioID then
          begin
            Portfolio := FPortfolios[I].Name;
            Break;
          end;
      if Portfolio = '' then
        Portfolio := DefaultPortfolioName;
    end;
    SelectItem(cboPortfolio, Portfolio);

    DateS := Trim(AOp.OccurredOn);
    D := Date;
    T := 0;
    if Length(DateS) >= 10 then
      if TryStrToDate(Copy(DateS, 1, 10), D, DefaultFormatSettings) then
      begin
        TimeS := Trim(Copy(DateS, 11, MaxInt));
        if (TimeS <> '') and not TryStrToTime(TimeS, T, DefaultFormatSettings) then
          T := 0;
      end
      else
        D := Date;
    dtDate.DateTime := D;
    dtTime.DateTime := D + T;

    FCoins := FApp.ListCoins;
    PopulateCoins(FCoins);
    SetCoinTextByID(AOp.CoinID);

    edtQty.Text := FmtQty(AOp.Qty);
    edtPrice.Text := FmtPrice(AOp.Price);

    cboCur.Items.Clear;
    for I := 0 to High(FCurrencies) do
      cboCur.Items.Add(FCurrencies[I].ID);
    Cur := AOp.CurID;
    if Cur = '' then
      Cur := DefaultBaseCur;
    SelectItem(cboCur, Cur);
    edtRate.Text := FmtRate(AOp.Rate);
    edtFee.Text := FmtFee(AOp.Fee);
    edtNote.Text := AOp.Note;

    RefreshTotal;
    LoadLots(APicks, FEditID = 0);
    UpdateLotsSum;
  finally
    FLoading := False;
  end;
end;

procedure TFormSell.LoadLots(const APicks: TLotPicks; AInitFifo: Boolean);
var
  Lots: TLotOptions;
  Qty: Int64;
  DateS: string;
begin
  if not dtDate.DateIsNull then
    DateS := FormatDateTime('yyyy-mm-dd hh:nn',
      Trunc(dtDate.DateTime) + Frac(dtTime.DateTime))
  else
    DateS := '9999-12-31 23:59';

  Lots := FApp.GetLotOptions(SelectedPortfolioID, SelectedCoin, DefaultBaseCur,
    DateS, FEditID);
  FLotList.Load(Lots, APicks);
  if AInitFifo and ParseScaled(edtQty.Text, 8, Qty) and (Qty > 0) then
    FLotList.InitFifo(Qty);
  UpdateLotsSum;
end;

procedure TFormSell.RefreshLots;
begin
  if FLoading then
    Exit;
  LoadLots(nil, True);
end;

procedure TFormSell.UpdateLotsSum;
var
  Qty: Int64;
  Valid: Boolean;
begin
  Valid := ParseScaled(edtQty.Text, 8, Qty) and (Qty > 0);
  if not Valid then
    Qty := 0;
  lblLotsSum.Caption := Format(rsLotsSumFmt,
    [FmtQty(FLotList.TotalDeduct), FmtQty(Qty)]);
  if Valid and (FLotList.TotalDeduct = Qty) then
    lblLotsSum.Font.Color := clDataPositive
  else
    lblLotsSum.Font.Color := clDataNegative;
end;

procedure TFormSell.ComboDropDown(Sender: TObject);
var
  List: TTyListBox;
  I: Integer;
begin
  List := TTyComboBox(Sender).PopupList;
  if List = nil then
    Exit;
  for I := 0 to List.ControlCount - 1 do
    if List.Controls[I] is TTyScrollBar then
    begin
      List.Controls[I].BorderSpacing.Right := 1;
      List.Controls[I].BorderSpacing.Top := 1;
      List.Controls[I].BorderSpacing.Bottom := 1;
    end;
  List.Realign;
end;

procedure TFormSell.cboCoinChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshLots;
end;

procedure TFormSell.cboPortfolioChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshLots;
end;

procedure TFormSell.dtDateChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshLots;
end;

procedure TFormSell.edtQtyChange(Sender: TObject);
var
  Qty: Int64;
begin
  if FLoading then
    Exit;
  RefreshTotal;
  if ParseScaled(edtQty.Text, 8, Qty) and (Qty > 0) then
    FLotList.InitFifo(Qty);
  UpdateLotsSum;
end;

procedure TFormSell.edtPriceChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshTotal;
end;

procedure TFormSell.cboCurChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  PrefillRate;
end;

procedure TFormSell.btnMarketClick(Sender: TObject);
var
  Coin, Cur: string;
  Price: Int64;
begin
  Coin := SelectedCoin;
  Cur := SelectedCur;
  if (Coin = '') or (Cur = '') then
  begin
    ShowErrors(rsNeedCoinAndCur, cboCoin);
    Exit;
  end;
  if FApp.GetQuote(Coin, Cur, Price) then
  begin
    edtPrice.Text := FmtPrice(Price);
    sbError.SimpleText := '';
    RefreshTotal;
  end
  else
    ShowErrors(Format(rsNoQuoteFor, [Coin, Cur]), edtPrice);
end;

procedure TFormSell.LotListChanged(Sender: TObject);
begin
  if FLoading then
    Exit;
  UpdateLotsSum;
end;

function TFormSell.Validate(var AOp: TOpRow; var APicks: TLotPicks): Boolean;
var
  Errs: TStringList;
  FirstBad: TWinControl;
  Qty, Price, Fee, Rate: Int64;
  S, Msg: string;
  I: Integer;
  QtyOk: Boolean;

  procedure Fail(const AField: string; AControl: TWinControl);
  begin
    Errs.Add(AField);
    if FirstBad = nil then
      FirstBad := AControl;
  end;

begin
  Errs := TStringList.Create;
  FirstBad := nil;
  try
    AOp := Default(TOpRow);
    AOp.Kind := okSell;
    AOp.ID := FEditID;

    if SelectedPortfolioID = 0 then
      Fail(rsErrPortfolio, cboPortfolio)
    else
      AOp.PortfolioID := SelectedPortfolioID;

    if dtDate.DateIsNull then
      Fail(rsErrDate, dtDate);
    if dtTime.DateIsNull then
      Fail(rsErrTime, dtTime);
    if (not dtDate.DateIsNull) and (not dtTime.DateIsNull) then
      AOp.OccurredOn := FormatDateTime('yyyy-mm-dd hh:nn',
        Trunc(dtDate.DateTime) + Frac(dtTime.DateTime));

    if SelectedCoin = '' then
      Fail(rsErrCoin, cboCoin)
    else
      AOp.CoinID := SelectedCoin;

    QtyOk := ParseScaled(edtQty.Text, 8, Qty) and (Qty > 0);
    if not QtyOk then
      Fail(rsErrQty, edtQty)
    else
      AOp.Qty := Qty;

    if not ParseScaled(edtPrice.Text, 8, Price) or (Price < 0) then
      Fail(rsErrPrice, edtPrice)
    else
      AOp.Price := Price;

    S := SelectedCur;
    if S = '' then
      Fail(rsErrCur, cboCur)
    else
      AOp.CurID := S;

    if not ParseScaled(edtRate.Text, 8, Rate) or (Rate <= 0) then
      Fail(rsErrRate, edtRate)
    else if (S = DefaultBaseCur) and (Rate <> OneRate) then
      Fail(rsErrBaseRate, edtRate)
    else
      AOp.Rate := Rate;

    if not ParseScaled(edtFee.Text, 4, Fee) or (Fee < 0) then
      Fail(rsErrFee, edtFee)
    else
      AOp.Fee := Fee;

    AOp.BaseCurID := DefaultBaseCur;
    AOp.Note := edtNote.Text;
    AOp.Amount := 0;

    APicks := FLotList.Picks;
    if QtyOk and (FLotList.TotalDeduct <> Qty) then
      Fail(rsErrLotsSum, FLotList);

    Result := Errs.Count = 0;
    if Result then
      sbError.SimpleText := ''
    else
    begin
      Msg := '';
      for I := 0 to Errs.Count - 1 do
      begin
        if I > 0 then
          Msg := Msg + ', ';
        Msg := Msg + Errs[I];
      end;
      ShowErrors(Format(rsCheckPrefix, [Msg]), FirstBad);
    end;
  finally
    Errs.Free;
  end;
end;

procedure TFormSell.btnOkClick(Sender: TObject);
var
  Op: TOpRow;
  Picks: TLotPicks;
  S: TSale;
  AID: Int64;
begin
  if not Validate(Op, Picks) then
  begin
    ModalResult := mrNone;
    Exit;
  end;
  try
    S := Default(TSale);
    S.ID := Op.ID;
    S.PortfolioID := Op.PortfolioID;
    S.CoinID := Op.CoinID;
    S.OccurredOn := Op.OccurredOn;
    S.CurID := Op.CurID;
    S.BaseCurID := Op.BaseCurID;
    S.Rate := Op.Rate;
    S.Qty := Op.Qty;
    S.Price := Op.Price;
    S.Fee := Op.Fee;
    S.Note := Op.Note;
    FApp.SaveSell(S, Picks, AID);
    ModalResult := mrOk;
  except
    on E: EAppError do
    begin
      ShowErrors(E.Message, nil);
      ModalResult := mrNone;
    end;
  end;
end;

initialization
  RegisterClasses([TTyButton, TTyEdit, TTyComboBox, TTyDateTimePicker,
    TTyPanel, TTyLabel, TTyCheckBox, TTyStatusBar]);
end.
