unit UITxEdit;

{$mode objfpc}{$H+}{$codepage utf8}

{ Диалог сделки: вкладки Buy / Sell, предзаполнение, Market Price, выбор партий
  для продажи (FIFO + перетаскивание). Монета выбирается только из загруженных в
  coinref. Сохраняет через TCoreApp; ошибки модели — в pnlError. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, ExtCtrls,
  tyControls.Button, tyControls.Edit, tyControls.ComboBox,
  tyControls.DateTimePicker, tyControls.Panel, tyControls.TyLabel,
  tyControls.Controller, tyControls.Types, tyControls.ListBox,
  tyControls.ScrollBar, tyControls.Segmented, tyControls.CheckBox,
  CoreTypes, CoreApp, UINumFmt, UIPalette, UILotList;

type
  TFormTxEdit = class(TForm)
    pnlButtons: TTyPanel;
    btnOk: TTyButton;
    btnCancel: TTyButton;
    pnlError: TTyPanel;
    pnlBody: TTyPanel;
    rowKind: TTyPanel;
    lblKind: TTyLabel;
    segKind: TTySegmented;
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
    procedure btnOkClick(Sender: TObject);
    procedure ComboDropDown(Sender: TObject);
    procedure segKindChange(Sender: TObject);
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
    FBaseCurID: string;
    FDefaultPortfolioID: Int64;
    FEditID: Int64;
    FEditKind: TOpKind;
    FLoading: Boolean;
    FLotList: TLotListEditor;
    FCoinIDs: TStringList;   // параллельно cboCoin.Items: coin_id
    FCoins: TCoinRefs;       // загруженный справочник coinref (единственный источник выбора)
    FSearching: Boolean;     // guard от рекурсии фильтра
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
    function CoinLabel(const C: TCoinRef): string;
    function CoinMatches(const C: TCoinRef; const Needle: string): Boolean;
    procedure PopulateCoins(const ACoins: TCoinRefs);
    procedure ApplyCoinFilter(const AText: string);
    function ResolveCoin(const AText: string; out AID: string): Boolean;
    procedure SetCoinTextByID(const AID: string);
  public
  end;

{ Показывает диалог. AOp — данные правки (для новой — Kind и поля по умолчанию).
  APicks — списания (для правки продажи). Сохраняет сам; True — форма перечитывает. }
function EditTransaction(AOwner: TComponent; AApp: TCoreApp; var AOp: TOpRow;
  const APicks: TLotPicks; const ADefaultPortfolioID: Int64;
  const ABaseCurID: string): Boolean;

implementation

const
  KindName: array [TOpKind] of string = ('Покупка', 'Продажа');

resourcestring
  rsCheckPrefix   = 'Проверьте: %s';
  rsNeedCoinAndCur = 'Укажите монету и валюту';
  rsNoQuoteFor    = 'Нет котировки для %s/%s';
  rsLotsSumFmt    = 'К списанию: %s из %s';
  rsErrType       = 'тип';
  rsErrDate       = 'дата';
  rsErrTime       = 'время';
  rsErrPortfolio  = 'портфель';
  rsErrCoin       = 'монета';
  rsErrQty        = 'количество';
  rsErrPrice      = 'цена';
  rsErrCur        = 'валюта';
  rsErrRate       = 'курс';
  rsErrFee        = 'комиссия';
  rsErrLotsSum    = 'сумма списаний ≠ количеству';

{$R *.lfm}

{ Сортировка монет по имени (без учёта регистра) — для выдачи поиска. }
procedure SortCoinRefsByName(var ACoins: TCoinRefs);

  procedure QuickSort(Lo, Hi: Integer);
  var
    I, J: Integer;
    Mid, Tmp: TCoinRef;
  begin
    if Hi <= Lo then
      Exit;
    I := Lo;
    J := Hi;
    Mid := ACoins[(Lo + Hi) div 2];
    repeat
      while CompareText(ACoins[I].Name, Mid.Name) < 0 do
        Inc(I);
      while CompareText(ACoins[J].Name, Mid.Name) > 0 do
        Dec(J);
      if I <= J then
      begin
        Tmp := ACoins[I];
        ACoins[I] := ACoins[J];
        ACoins[J] := Tmp;
        Inc(I);
        Dec(J);
      end;
    until I > J;
    QuickSort(Lo, J);
    QuickSort(I, Hi);
  end;

begin
  if Length(ACoins) > 1 then
    QuickSort(0, High(ACoins));
end;

function EditTransaction(AOwner: TComponent; AApp: TCoreApp; var AOp: TOpRow;
  const APicks: TLotPicks; const ADefaultPortfolioID: Int64;
  const ABaseCurID: string): Boolean;
var
  Dlg: TFormTxEdit;
begin
  Dlg := TFormTxEdit.Create(AOwner);
  try
    Dlg.FApp := AApp;
    Dlg.FBaseCurID := ABaseCurID;
    Dlg.FDefaultPortfolioID := ADefaultPortfolioID;
    Dlg.FPortfolios := AApp.ListPortfolios;
    Dlg.FCurrencies := AApp.ListCurrencies;
    Dlg.SetData(AOp, APicks);
    Result := Dlg.ShowModal = mrOk;
  finally
    Dlg.Free;
  end;
end;

{ TFormTxEdit }

procedure TFormTxEdit.FormCreate(Sender: TObject);
begin
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--surface', TyRGB(255, 255, 255)));
  pnlError.Font.Color := clDataNegative;
  FCoinIDs := TStringList.Create;
  FLoading := True;
  FLotList := TLotListEditor.Create(Self);
  FLotList.Parent := pnlLotList;
  FLotList.Align := alClient;
  FLotList.OnChanged := @LotListChanged;
  FLoading := False;
end;

procedure TFormTxEdit.FormDestroy(Sender: TObject);
begin
  FCoinIDs.Free;
end;

procedure TFormTxEdit.SelectItem(ACbo: TTyComboBox; const AValue: string);
var
  I: Integer;
begin
  I := ACbo.Items.IndexOf(AValue);
  if (I < 0) and (ACbo.Items.Count > 0) then
    I := 0;
  ACbo.ItemIndex := I;
end;

function TFormTxEdit.SelectedText(ACbo: TTyComboBox): string;
begin
  if (ACbo.ItemIndex >= 0) and (ACbo.ItemIndex < ACbo.Items.Count) then
    Result := ACbo.Items[ACbo.ItemIndex]
  else
    Result := '';
end;

function TFormTxEdit.SelectedPortfolioID: Int64;
var
  I: Integer;
begin
  I := cboPortfolio.ItemIndex;
  if (I >= 0) and (I < Length(FPortfolios)) then
    Result := FPortfolios[I].ID
  else
    Result := 0;
end;

function TFormTxEdit.SelectedCur: string;
begin
  Result := SelectedText(cboCur);
end;

function TFormTxEdit.SelectedCoin: string;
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

function TFormTxEdit.CoinLabel(const C: TCoinRef): string;
begin
  Result := C.Name;
  if C.Symbol <> '' then
    Result := Result + ' (' + UpperCase(C.Symbol) + ')';
end;

procedure TFormTxEdit.PopulateCoins(const ACoins: TCoinRefs);
var
  I: Integer;
begin
  cboCoin.Items.Clear;
  FCoinIDs.Clear;
  for I := 0 to High(ACoins) do
  begin
    cboCoin.Items.Add(CoinLabel(ACoins[I]));
    FCoinIDs.Add(ACoins[I].ID);
  end;
end;

function TFormTxEdit.CoinMatches(const C: TCoinRef; const Needle: string): Boolean;
var
  IdS, SymS, NameS: string;
begin
  IdS := LowerCase(C.ID);
  SymS := LowerCase(C.Symbol);
  NameS := LowerCase(C.Name);
  Result := (Pos(Needle, IdS) > 0) or (Pos(Needle, SymS) > 0) or (Pos(Needle, NameS) > 0);
end;

procedure TFormTxEdit.ApplyCoinFilter(const AText: string);
const
  MaxResults = 50;
var
  I: Integer;
  Needle: string;
  Matches: TCoinRefs;
begin
  { Текст уже соответствует выбранному пункту (клик по списку) — не перефильтровывать. }
  if (cboCoin.ItemIndex >= 0) and (cboCoin.ItemIndex < cboCoin.Items.Count)
    and (cboCoin.Items[cboCoin.ItemIndex] = AText) then
    Exit;
  if AText = '' then
  begin
    PopulateCoins(FCoins);
    Exit;
  end;
  Needle := LowerCase(AText);
  Matches := nil;
  for I := 0 to High(FCoins) do
    if CoinMatches(FCoins[I], Needle) then
    begin
      SetLength(Matches, Length(Matches) + 1);
      Matches[High(Matches)] := FCoins[I];
    end;
  SortCoinRefsByName(Matches);
  if Length(Matches) > MaxResults then
    SetLength(Matches, MaxResults);
  PopulateCoins(Matches);
  if Length(Matches) > 0 then
    cboCoin.DroppedDown := True;
end;

function TFormTxEdit.ResolveCoin(const AText: string; out AID: string): Boolean;
var
  I, SymHits: Integer;
  L, SymHit: string;
begin
  Result := False;
  L := LowerCase(Trim(AText));
  if L = '' then
    Exit;
  { 1) точный coin_id }
  for I := 0 to High(FCoins) do
    if LowerCase(FCoins[I].ID) = L then
    begin
      AID := FCoins[I].ID;
      Exit(True);
    end;
  { 2) точное имя }
  for I := 0 to High(FCoins) do
    if LowerCase(FCoins[I].Name) = L then
    begin
      AID := FCoins[I].ID;
      Exit(True);
    end;
  { 3) точный символ, только если он однозначен }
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

procedure TFormTxEdit.SetCoinTextByID(const AID: string);
var
  I: Integer;
begin
  I := FCoinIDs.IndexOf(AID);
  if I >= 0 then
    cboCoin.ItemIndex := I
  else
    cboCoin.Text := AID;
end;

procedure TFormTxEdit.ShowErrors(const AMsg: string; AFocus: TWinControl);
begin
  pnlError.Caption := AMsg;
  pnlError.Visible := True;
  if AFocus <> nil then
    AFocus.SetFocus;
end;

procedure TFormTxEdit.RefreshTotal;
var
  Qty, Price: Int64;
begin
  if ParseScaled(edtQty.Text, 8, Qty) and ParseScaled(edtPrice.Text, 8, Price) then
    lblTotalValue.Caption := FmtMoney((Qty / ScaleQty) * (Price / ScalePrice))
  else
    lblTotalValue.Caption := '—';
end;

procedure TFormTxEdit.PrefillRate;
var
  Cur: string;
  Rate: Int64;
begin
  Cur := SelectedCur;
  if Cur = '' then
    Exit;
  if FApp.GetFxRate(Cur, FBaseCurID, Rate) then
    edtRate.Text := FmtRate(Rate)
  else
    edtRate.Text := '';
end;

procedure TFormTxEdit.SetData(const AOp: TOpRow; const APicks: TLotPicks);
var
  I: Integer;
  Portfolio: string;
  DateS, TimeS: string;
  D, T: TDateTime;
  Cur: string;
begin
  FLoading := True;
  try
    segKind.Items.Clear;
    segKind.Items.Add(KindName[okBuy]);
    segKind.Items.Add(KindName[okSell]);
    segKind.ItemIndex := Ord(AOp.Kind);
    FEditKind := AOp.Kind;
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
      Cur := FBaseCurID;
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

procedure TFormTxEdit.LoadLots(const APicks: TLotPicks; AInitFifo: Boolean);
var
  Lots: TLotOptions;
  Qty: Int64;
  DateS: string;
begin
  pnlLots.Visible := segKind.ItemIndex = Ord(okSell);
  if not pnlLots.Visible then
    Exit;

  if not dtDate.DateIsNull then
    DateS := FormatDateTime('yyyy-mm-dd hh:nn',
      Trunc(dtDate.DateTime) + Frac(dtTime.DateTime))
  else
    DateS := '9999-12-31 23:59';

  Lots := FApp.GetLotOptions(SelectedPortfolioID, SelectedCoin, FBaseCurID,
    DateS, FEditID);
  FLotList.Load(Lots, APicks);
  if AInitFifo and ParseScaled(edtQty.Text, 8, Qty) and (Qty > 0) then
    FLotList.InitFifo(Qty);
  UpdateLotsSum;
end;

procedure TFormTxEdit.RefreshLots;
begin
  if FLoading then
    Exit;
  LoadLots(nil, True);
end;

procedure TFormTxEdit.UpdateLotsSum;
var
  Qty: Int64;
begin
  if not ParseScaled(edtQty.Text, 8, Qty) then
    Qty := 0;
  lblLotsSum.Caption := Format(rsLotsSumFmt,
    [FmtQty(FLotList.TotalDeduct), FmtQty(Qty)]);
  if FLotList.TotalDeduct = Qty then
    lblLotsSum.Font.Color := clDataPositive
  else
    lblLotsSum.Font.Color := clDataNegative;
end;

procedure TFormTxEdit.ComboDropDown(Sender: TObject);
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

procedure TFormTxEdit.segKindChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshLots;
  UpdateLotsSum;
end;

procedure TFormTxEdit.cboCoinChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  if not FSearching then
  begin
    FSearching := True;
    try
      ApplyCoinFilter(Trim(cboCoin.Text));
    finally
      FSearching := False;
    end;
  end;
  RefreshLots;
end;

procedure TFormTxEdit.cboPortfolioChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshLots;
end;

procedure TFormTxEdit.dtDateChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshLots;
end;

procedure TFormTxEdit.edtQtyChange(Sender: TObject);
var
  Qty: Int64;
begin
  if FLoading then
    Exit;
  RefreshTotal;
  if segKind.ItemIndex = Ord(okSell) then
  begin
    if ParseScaled(edtQty.Text, 8, Qty) and (Qty > 0) then
      FLotList.InitFifo(Qty);
    UpdateLotsSum;
  end;
end;

procedure TFormTxEdit.edtPriceChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  RefreshTotal;
end;

procedure TFormTxEdit.cboCurChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  PrefillRate;
end;

procedure TFormTxEdit.btnMarketClick(Sender: TObject);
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
    RefreshTotal;
  end
  else
    ShowErrors(Format(rsNoQuoteFor, [Coin, Cur]), btnMarket);
end;

procedure TFormTxEdit.LotListChanged(Sender: TObject);
begin
  if FLoading then
    Exit;
  UpdateLotsSum;
end;

function TFormTxEdit.Validate(var AOp: TOpRow; var APicks: TLotPicks): Boolean;
var
  Errs: TStringList;
  FirstBad: TWinControl;
  Qty, Price, Fee, Rate: Int64;
  S, Msg: string;
  I: Integer;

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
    AOp.Kind := TOpKind(segKind.ItemIndex);
    AOp.ID := FEditID;
    if AOp.Kind <> FEditKind then
      AOp.ID := 0;

    if (segKind.ItemIndex < 0) or (segKind.ItemIndex > Ord(High(TOpKind))) then
      Fail(rsErrType, segKind);

    if dtDate.DateIsNull then
      Fail(rsErrDate, dtDate);
    if dtTime.DateIsNull then
      Fail(rsErrTime, dtTime);
    if (not dtDate.DateIsNull) and (not dtTime.DateIsNull) then
      AOp.OccurredOn := FormatDateTime('yyyy-mm-dd hh:nn',
        Trunc(dtDate.DateTime) + Frac(dtTime.DateTime));

    if SelectedPortfolioID = 0 then
      Fail(rsErrPortfolio, cboPortfolio)
    else
      AOp.PortfolioID := SelectedPortfolioID;

    if SelectedCoin = '' then
      Fail(rsErrCoin, cboCoin)
    else
      AOp.CoinID := SelectedCoin;

    if not ParseScaled(edtQty.Text, 8, Qty) or (Qty <= 0) then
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
    else
      AOp.Rate := Rate;

    if not ParseScaled(edtFee.Text, 4, Fee) or (Fee < 0) then
      Fail(rsErrFee, edtFee)
    else
      AOp.Fee := Fee;

    AOp.BaseCurID := FBaseCurID;
    AOp.Note := edtNote.Text;
    AOp.Amount := (AOp.Qty / ScaleQty) * (AOp.Price / ScalePrice);

    if AOp.Kind = okSell then
    begin
      APicks := FLotList.Picks;
      if FLotList.TotalDeduct <> AOp.Qty then
        Fail(rsErrLotsSum, FLotList);
    end
    else
      APicks := nil;

    Result := Errs.Count = 0;
    if Result then
      pnlError.Visible := False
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

procedure TFormTxEdit.btnOkClick(Sender: TObject);
var
  Op: TOpRow;
  Picks: TLotPicks;
  P: TPurchase;
  S: TSale;
  AID: Int64;
begin
  if not Validate(Op, Picks) then
  begin
    ModalResult := mrNone;
    Exit;
  end;
  try
    if Op.Kind = okBuy then
    begin
      P := Default(TPurchase);
      P.ID := Op.ID;
      P.PortfolioID := Op.PortfolioID;
      P.CoinID := Op.CoinID;
      P.OccurredOn := Op.OccurredOn;
      P.CurID := Op.CurID;
      P.BaseCurID := Op.BaseCurID;
      P.Rate := Op.Rate;
      P.Qty := Op.Qty;
      P.Price := Op.Price;
      P.Fee := Op.Fee;
      P.Note := Op.Note;
      FApp.EnsureCoin(P.CoinID);
      FApp.SaveBuy(P, AID);
    end
    else
    begin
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
      FApp.EnsureCoin(S.CoinID);
      FApp.SaveSell(S, Picks, AID);
    end;
    ModalResult := mrOk;
  except
    on E: EAppError do
    begin
      ShowErrors(E.Message, btnOk);
      ModalResult := mrNone;
    end;
  end;
end;

initialization
  RegisterClasses([TTyButton, TTyEdit, TTyComboBox, TTyDateTimePicker,
    TTyPanel, TTyLabel, TTySegmented, TTyCheckBox]);
end.
