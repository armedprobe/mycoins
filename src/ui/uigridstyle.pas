unit UIGridStyle;

{$mode objfpc}{$H+}{$codepage utf8}

{ Общие метрики и правила отрисовки таблиц данных (spec/5-ui.md §5.4).
  Используются основной таблицей и редактором партий, чтобы у них были
  одинаковые геометрия, шрифт и обрезка текста. }

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, LCLType, LazUTF8;

const
  GridHeaderHeight = 40;
  GridFooterHeight = 40;
  GridRowHeight = 28;
  GridIndent = 16;
  GridMinColWidth = 80;
  GridBadgeHeight = 20;
  GridBadgeRadius = 4;
  GridDotZone = 20;
  GridLinkGap = 16;
  GridEllipsis = #$E2#$80#$A6;  // U+2026, записан байтами UTF-8: литерал стал бы WideString

{ Логический размер 96 DPI в пиксели текущего экрана. }
function GridPx(AValue: Integer): Integer;

{ Обрезание текста по фактическому шрифту холста с многоточием. }
function GridFitText(ACanvas: TCanvas; const AText: string;
  AMaxWidth: Integer): string;

implementation

function GridPx(AValue: Integer): Integer;
var
  Dpi: Integer;
begin
  Dpi := Screen.PixelsPerInch;
  if Dpi <= 0 then
    Dpi := 96;
  Result := MulDiv(AValue, Dpi, 96);
end;

function GridFitText(ACanvas: TCanvas; const AText: string;
  AMaxWidth: Integer): string;
var
  Len: Integer;
begin
  Result := AText;
  if (AMaxWidth <= 0) or (ACanvas.TextWidth(Result) <= AMaxWidth) then
    Exit;
  Len := UTF8Length(Result);
  while (Len > 0) and (ACanvas.TextWidth(UTF8Copy(Result, 1, Len) + GridEllipsis)
    > AMaxWidth) do
    Dec(Len);
  if Len > 0 then
    Result := UTF8Copy(Result, 1, Len) + GridEllipsis
  else
    Result := '';
end;

end.
