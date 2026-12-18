unit UITxEdit;

{$mode objfpc}{$H+}{$codepage utf8}

{ Диалог правки операции: предзаполнение, валидация по Ok, возврат полей.
  Контролы — TyControls (тема библиотеки). }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs,
  tyControls.Button, tyControls.Edit, tyControls.ComboBox,
  tyControls.DateTimePicker, tyControls.Panel, tyControls.TyLabel,
  tyControls.Controller, tyControls.Types, tyControls.ListBox,
  tyControls.ScrollBar, tyControls.StatusBar, UIMainData, UINumFmt, UIPalette;

type
  TFormTxEdit = class(TForm)
    pnlButtons: TTyPanel;
    btnOk: TTyButton;
    btnCancel: TTyButton;
    pnlError: TTyPanel;
    pnlBody: TTyPanel;
    rowDate: TTyPanel;
    lblDate: TTyLabel;
    dtDate: TTyDateTimePicker;
    dtTime: TTyDateTimePicker;
    rowKind: TTyPanel;
    lblKind: TTyLabel;
    cboKind: TTyComboBox;
    rowCoin: TTyPanel;
    lblCoin: TTyLabel;
    cboCoin: TTyComboBox;
    rowPortfolio: TTyPanel;
    lblPortfolio: TTyLabel;
    cboPortfolio: TTyComboBox;
    rowQty: TTyPanel;
    lblQty: TTyLabel;
    edtQty: TTyEdit;
    rowPrice: TTyPanel;
    lblPrice: TTyLabel;
    edtPrice: TTyEdit;
    rowCur: TTyPanel;
    lblCur: TTyLabel;
    cboCur: TTyComboBox;
    edtRate: TTyEdit;
    rowFee: TTyPanel;
    lblFee: TTyLabel;
    edtFee: TTyEdit;
    rowNote: TTyPanel;
    lblNote: TTyLabel;
    edtNote: TTyEdit;
    {$warn 5024 off}
    procedure FormCreate(Sender: TObject);
    procedure btnOkClick(Sender: TObject);
    procedure ComboDropDown(Sender: TObject);
  private
    FBaseCurID: string;
    FResult: TOpRow;
    function Validate(out AOp: TOpRow): Boolean;
    function SelectedText(ACbo: TTyComboBox): string;
    procedure SelectItem(ACbo: TTyComboBox; const AValue: string);
    procedure SetData(const AOp: TOpRow; const ADefaultPortfolio: string);
    procedure ShowErrors(const AMsg: string; AFocus: TWinControl);
  public
    property ResultOp: TOpRow read FResult;
  end;

{ ACoins/APortfolios/ACurrencies — списки для выпадающих списков (CoinID,
  имя портфеля, код валюты). По Ok возвращает True и обновлённую копию AOp. }
function EditTransaction(AOwner: TComponent; var AOp: TOpRow;
  ACoins, APortfolios, ACurrencies: TStrings;
  const ADefaultPortfolio, ABaseCurID: string): Boolean;

implementation

const
  KindName: array [TOpKind] of string = ('Покупка', 'Продажа');
  ErrorPrefix: string = 'Проверьте: ';

{$R *.lfm}

{ Строгий разбор десятичного числа в Int64 с масштабом ADecimals.
  Допустимы только цифры, один разделитель '.' и пробелы-разделители тысяч;
  лишние знаки после точки — ошибка, а не округление. }
function ParseScaled(const S: string; ADecimals: Integer;
  out AValue: Int64): Boolean;
var
  T, IntPart, FracPart: string;
  I, DotPos: Integer;
  Digit: Integer;
  Acc, Factor, Frac, FracScale: Int64;
begin
  Result := False;
  AValue := 0;
  T := Trim(S);
  T := StringReplace(T, ' ', '', [rfReplaceAll]);
  if T = '' then
    Exit;
  DotPos := Pos('.', T);
  if DotPos > 0 then
  begin
    IntPart := Copy(T, 1, DotPos - 1);
    FracPart := Copy(T, DotPos + 1, MaxInt);
    if (IntPart = '') or (FracPart = '') or (Pos('.', FracPart) > 0)
      or (Length(FracPart) > ADecimals) then
      Exit;
  end
  else
  begin
    IntPart := T;
    FracPart := '';
  end;

  Acc := 0;
  for I := 1 to Length(IntPart) do
  begin
    if not (IntPart[I] in ['0'..'9']) then
      Exit;
    Digit := Ord(IntPart[I]) - Ord('0');
    if Acc > (High(Int64) - Digit) div 10 then
      Exit;
    Acc := Acc * 10 + Digit;
  end;

  Factor := 1;
  for I := 1 to ADecimals do
    Factor := Factor * 10;
  if Acc > High(Int64) div Factor then
    Exit;
  Acc := Acc * Factor;

  Frac := 0;
  for I := 1 to Length(FracPart) do
  begin
    if not (FracPart[I] in ['0'..'9']) then
      Exit;
    Frac := Frac * 10 + Ord(FracPart[I]) - Ord('0');
  end;
  FracScale := 1;
  for I := Length(FracPart) + 1 to ADecimals do
    FracScale := FracScale * 10;
  Frac := Frac * FracScale;
  if Acc > High(Int64) - Frac then
    Exit;

  AValue := Acc + Frac;
  Result := True;
end;

function EditTransaction(AOwner: TComponent; var AOp: TOpRow;
  ACoins, APortfolios, ACurrencies: TStrings;
  const ADefaultPortfolio, ABaseCurID: string): Boolean;
var
  Dlg: TFormTxEdit;
begin
  Dlg := TFormTxEdit.Create(AOwner);
  try
    Dlg.FBaseCurID := ABaseCurID;
    Dlg.cboKind.Items.Clear;
    Dlg.cboKind.Items.Add(KindName[okBuy]);
    Dlg.cboKind.Items.Add(KindName[okSell]);
    Dlg.cboCoin.Items.Assign(ACoins);
    Dlg.cboPortfolio.Items.Assign(APortfolios);
    Dlg.cboCur.Items.Assign(ACurrencies);
    Dlg.SetData(AOp, ADefaultPortfolio);
    Dlg.ActiveControl := Dlg.dtDate;
    Result := Dlg.ShowModal = mrOk;
    if Result then
    begin
      AOp := Dlg.ResultOp;
      AOp.BaseCurID := ABaseCurID;
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TFormTxEdit.FormCreate(Sender: TObject);
begin
  Color := TyColorToLCL(TyDefaultController.Model.ResolveColorToken(
    '--surface', TyRGB(255, 255, 255)));
  pnlError.Font.Color := clDataNegative;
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

procedure TFormTxEdit.SetData(const AOp: TOpRow;
  const ADefaultPortfolio: string);
var
  Cur, Portfolio, DateS, TimeS: string;
  D, T: TDateTime;
begin
  DateS := Trim(AOp.OccurredOn);
  D := Date;
  T := 0;
  if Length(DateS) >= 10 then
  begin
    if TryStrToDate(Copy(DateS, 1, 10), D, DefaultFormatSettings) then
    begin
      TimeS := Trim(Copy(DateS, 11, MaxInt));
      if (TimeS <> '') and not TryStrToTime(TimeS, T, DefaultFormatSettings) then
        T := 0;
    end
    else
      D := Date;
  end;
  dtDate.DateTime := D;
  dtTime.DateTime := D + T;

  cboKind.ItemIndex := Ord(AOp.Kind);

  SelectItem(cboCoin, AOp.CoinID);
  Portfolio := AOp.Portfolio;
  if Portfolio = '' then
  begin
    Portfolio := ADefaultPortfolio;
    if Portfolio = '' then
      Portfolio := 'Основной';
  end;
  SelectItem(cboPortfolio, Portfolio);

  edtQty.Text := FmtQty(AOp.Qty);
  edtPrice.Text := FmtPrice(AOp.Price);
  Cur := AOp.CurID;
  if Cur = '' then
    Cur := FBaseCurID;
  SelectItem(cboCur, Cur);
  edtRate.Text := FmtRate(AOp.Rate);
  edtFee.Text := FmtMoney(AOp.Fee / ScaleFee);
  edtNote.Text := AOp.Note;
end;

procedure TFormTxEdit.ShowErrors(const AMsg: string; AFocus: TWinControl);
begin
  pnlError.Caption := AMsg;
  pnlError.Visible := True;
  if AFocus <> nil then
    AFocus.SetFocus;
end;

function TFormTxEdit.Validate(out AOp: TOpRow): Boolean;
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
    AOp := FResult;

    if dtDate.DateIsNull then
      Fail('дата', dtDate);
    if dtTime.DateIsNull then
      Fail('время', dtTime);
    if (not dtDate.DateIsNull) and (not dtTime.DateIsNull) then
      AOp.OccurredOn := FormatDateTime('yyyy-mm-dd hh:nn',
        Trunc(dtDate.DateTime) + Frac(dtTime.DateTime));

    if (cboKind.ItemIndex < 0) or (cboKind.ItemIndex > Ord(High(TOpKind))) then
      Fail('тип', cboKind)
    else
      AOp.Kind := TOpKind(cboKind.ItemIndex);

    if SelectedText(cboCoin) = '' then
      Fail('монета', cboCoin)
    else
      AOp.CoinID := SelectedText(cboCoin);

    if SelectedText(cboPortfolio) = '' then
      Fail('портфель', cboPortfolio)
    else
      AOp.Portfolio := SelectedText(cboPortfolio);

    if not ParseScaled(edtQty.Text, 8, Qty) or (Qty <= 0) then
      Fail('количество', edtQty)
    else
      AOp.Qty := Qty;

    if not ParseScaled(edtPrice.Text, 8, Price) or (Price < 0) then
      Fail('цена', edtPrice)
    else
      AOp.Price := Price;

    S := SelectedText(cboCur);
    if S = '' then
      Fail('валюта', cboCur)
    else
      AOp.CurID := S;

    if not ParseScaled(edtRate.Text, 8, Rate) or (Rate <= 0) then
      Fail('курс', edtRate)
    else
      AOp.Rate := Rate;

    if not ParseScaled(edtFee.Text, 4, Fee) or (Fee < 0) then
      Fail('комиссия', edtFee)
    else
      AOp.Fee := Fee;

    AOp.Note := edtNote.Text;
    AOp.Amount := (AOp.Qty / ScaleQty) * (AOp.Price / ScalePrice);
    if AOp.Kind = okBuy then
      AOp.PnL := 0;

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
      ShowErrors(ErrorPrefix + Msg, FirstBad);
    end;
  finally
    Errs.Free;
  end;
end;

procedure TFormTxEdit.btnOkClick(Sender: TObject);
var
  Op: TOpRow;
begin
  if Validate(Op) then
  begin
    FResult := Op;
    ModalResult := mrOk;
  end
  else
    ModalResult := mrNone;
end;

initialization
  RegisterClasses([TTyButton, TTyEdit, TTyComboBox, TTyDateTimePicker,
    TTyPanel, TTyLabel, TTyStatusBar]);
end.
