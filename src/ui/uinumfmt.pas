unit UINumFmt;

{$mode objfpc}{$H+}{$codepage utf8}

interface

{ Форматирование и строгий разбор чисел для UI. Масштабы хранения — в CoreTypes
  (spec/2-model.md). Знак валюты не выводится: валюта одна на весь экран и видна
  в тулбаре. }

function FmtQty(Value: Int64): string;
function FmtPrice(Value: Int64): string;
function FmtPriceValue(Value: Double): string;
function FmtRate(Value: Int64): string;
function FmtFee(Value: Int64): string;
function FmtMoney(Value: Double): string;
function FmtPnl(Value: Double): string;

{ Строгий разбор десятичного числа в Int64 с масштабом ADecimals.
  Допустимы цифры, один разделитель '.' и пробелы-разделители тысяч; лишние
  знаки после точки — ошибка, а не округление (spec/2-model.md). }
function ParseScaled(const S: string; ADecimals: Integer; out AValue: Int64): Boolean;

implementation

uses
  SysUtils, CoreTypes;

function FmtQty(Value: Int64): string;
begin
  Result := FormatFloat('#,##0.########', Value / ScaleQty);
end;

function FmtPrice(Value: Int64): string;
begin
  Result := FormatFloat('#,##0.00########', Value / ScalePrice);
end;

function FmtPriceValue(Value: Double): string;
begin
  Result := FormatFloat('#,##0.00########', Value);
end;

function FmtRate(Value: Int64): string;
begin
  Result := FormatFloat('#,##0.########', Value / ScaleRate);
end;

function FmtFee(Value: Int64): string;
begin
  Result := FormatFloat('#,##0.00##', Value / ScaleFee);
end;

function FmtMoney(Value: Double): string;
begin
  Result := FormatFloat('#,##0.00', Value);
end;

function FmtPnl(Value: Double): string;
begin
  Result := FormatFloat('#,##0.00', Value);
  if Value > 0 then
    Result := '+' + Result;
end;

function ParseScaled(const S: string; ADecimals: Integer; out AValue: Int64): Boolean;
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

end.
