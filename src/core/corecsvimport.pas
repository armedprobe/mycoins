unit CoreCsvImport;

{$mode objfpc}{$H+}{$codepage utf8}

{ Разбор CSV-файла импорта сделок (ТЗ 2026-12-22-csv-import, разделы 3–4):
  словари, правила F (файл), H (заголовок), V (значения строки), R1–R2
  (справочники). Запись сделок, FIFO и транзакция — в CoreApp. Без LCL. }

interface

uses
  SysUtils, Classes, csvdocument, CoreTypes;

type
  TCsvParseStatus = (cpsFileRefused, cpsParsed);

  { Строка, прошедшая правила разбора (V1–V11, R1–R2) и готовая к шагу 7. }
  TCsvParsedRow = record
    LineNo: Integer;
    FileIndex: Integer;
    RawLine: string;
    FieldCount: Integer;
    OccurredOn: string;
    Kind: TOpKind;
    CoinID: string;
    Qty: Int64;
    Price: Int64;
    Fee: Int64;
    CurID: string;
    BaseCurID: string;
    Rate: Int64;
  end;
  TCsvParsedRows = array of TCsvParsedRow;

  { Ошибка строки для списка ошибок и файла <имя>-failed.csv. }
  TCsvImportIssue = record
    LineNo: Integer;
    Code: string;
    Text: string;
    RawLine: string;
    FieldCount: Integer;
  end;
  TCsvImportIssues = array of TCsvImportIssue;

  TCsvParseResult = record
    Status: TCsvParseStatus;
    RefusalCode: string;
    RefusalText: string;
    HeaderLine: string;
    HeaderColCount: Integer;
    Rows: TCsvParsedRows;
    Issues: TCsvImportIssues;
  end;

  TCsvImportOutcome = (cioNotStarted, cioFileRefused, cioDone, cioDbError);

  TCsvImportResult = record
    Outcome: TCsvImportOutcome;
    RefusalCode: string;
    Message: string;
    Purchases: Integer;
    Sales: Integer;
    Issues: TCsvImportIssues;
    FailedPath: string;
    FailedWriteError: string;
  end;

{ Читает и разбирает файл по правилам F, H, V, R1–R2. }
function ParseCsvImportFile(const APath: string; const ACoins: TCoinRefs): TCsvParseResult;

{ Добавляет ошибку строки в список (общий хелпер разбора и импорта). }
procedure AddCsvIssue(var AIssues: TCsvImportIssues; ALineNo, AFieldCount: Integer;
  const ARawLine, ACode, AText: string);

{ Путь файла ошибок <папка исходного>/<имя>-failed.csv. }
function CsvFailedPath(const APath: string): string;

{ Записывает файл ошибок по шагу 9 раздела 5. Исключение — ошибка ввода-вывода. }
procedure WriteCsvFailedFile(const APath, AHeaderLine: string;
  AHeaderColCount: Integer; const AIssues: TCsvImportIssues;
  out AFailedPath: string);

{ Точное десятичное представление масштабированного количества (1e8) без округления. }
function ScaledQtyText(AValue: Int64): string;

implementation

resourcestring
  rsCsvReadError = 'не удалось прочитать файл: %s';
  rsCsvMissingFields = 'не сопоставлены обязательные поля: %s';
  rsCsvFeeColumnUnsupported = 'колонка комиссии вне словаря: %s';
  rsCsvDuplicateField = 'две колонки для одного поля: %s';
  rsCsvEmptyRequired = 'пустое обязательное поле: %s';
  rsCsvErrorHeaderSuffix = ',Ошибка';

type
  TLogicalField = (lfDate, lfTime, lfOp, lfAsset, lfQty, lfPrice,
    lfPriceCur, lfFee, lfFeeCur);

  TCsvRecord = record
    LineNo: Integer;
    Raw: string;
  end;
  TCsvRecords = array of TCsvRecord;

  TDecimalParse = (dpOk, dpInvalid, dpTooManyDecimals);

const
  FieldTitles: array[TLogicalField] of string = (
    'Дата', 'Время', 'Тип операции', 'Актив', 'Количество', 'Цена',
    'Валюта цены', 'Комиссия', 'Валюта комиссии');

  RequiredFields: array[0..5] of TLogicalField = (
    lfDate, lfOp, lfAsset, lfQty, lfPrice, lfPriceCur);

  { Словарь синонимов колонок (3.1), уже в нижнем регистре. }
  DateSynonyms: array[0..7] of string = (
    'дата и время', 'дата время', 'datetime', 'date time',
    'дата', 'date', 'дата сделки', 'дата операции');
  TimeSynonyms: array[0..3] of string = (
    'время', 'time', 'время сделки', 'время операции');
  OpSynonyms: array[0..4] of string = (
    'тип', 'тип операции', 'операция', 'type', 'side');
  AssetSynonyms: array[0..5] of string = (
    'актив', 'монета', 'тикер', 'asset', 'coin', 'ticker');
  QtySynonyms: array[0..3] of string = (
    'количество', 'кол-во', 'qty', 'quantity');
  PriceSynonyms: array[0..2] of string = (
    'цена', 'цена за единицу', 'price');
  PriceCurSynonyms: array[0..2] of string = (
    'валюта цены', 'валюта', 'price currency');
  FeeSynonyms: array[0..4] of string = (
    'комиссия', 'комиссия (usd)', 'fee', 'fee (usd)', 'commission');
  FeeCurSynonyms: array[0..1] of string = (
    'валюта комиссии', 'fee currency');

  BuyTypes: array[0..3] of string = ('buy', 'покупка', 'купить', 'purchase');
  SellTypes: array[0..3] of string = ('sell', 'продажа', 'продать', 'sale');

function InList(const AValue: string; const AList: array of string): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(AList) do
    if AValue = AList[I] then
      Exit(True);
  Result := False;
end;

{ Нижний регистр UTF-8 для ASCII и кириллицы. }
function Utf8Lower(const S: string): string;
var
  I: Integer;
  B0, B1: Byte;
begin
  Result := S;
  I := 1;
  while I <= Length(Result) do
  begin
    B0 := Ord(Result[I]);
    if (B0 >= Ord('A')) and (B0 <= Ord('Z')) then
      Result[I] := Chr(B0 + 32)
    else if (B0 = $D0) and (I < Length(Result)) then
    begin
      B1 := Ord(Result[I + 1]);
      if (B1 >= $90) and (B1 <= $9F) then
      begin
        Result[I + 1] := Chr(B1 + $20);
        Inc(I);
      end
      else if (B1 >= $A0) and (B1 <= $AF) then
      begin
        Result[I] := #$D1;
        Result[I + 1] := Chr($80 + (B1 - $A0));
        Inc(I);
      end
      else if B1 = $81 then
      begin
        Result[I] := #$D1;
        Result[I + 1] := #$91;
        Inc(I);
      end;
    end;
    Inc(I);
  end;
end;

function StripBom(const S: string): string;
begin
  if (Length(S) >= 3) and (Ord(S[1]) = $EF) and (Ord(S[2]) = $BB)
    and (Ord(S[3]) = $BF) then
    Result := Copy(S, 4, MaxInt)
  else
    Result := S;
end;

function NormalizeHeader(const S: string): string;
var
  T, R: string;
  I: Integer;
  LastSpace: Boolean;
begin
  T := Trim(StripBom(S));
  R := '';
  LastSpace := False;
  for I := 1 to Length(T) do
    if (T[I] = ' ') or (T[I] = #9) then
    begin
      if not LastSpace then
      begin
        R := R + ' ';
        LastSpace := True;
      end;
    end
    else
    begin
      R := R + T[I];
      LastSpace := False;
    end;
  Result := Utf8Lower(Trim(R));
end;

function SynonymField(const ANorm: string; out AField: TLogicalField): Boolean;
begin
  if InList(ANorm, DateSynonyms) then
    AField := lfDate
  else if InList(ANorm, TimeSynonyms) then
    AField := lfTime
  else if InList(ANorm, OpSynonyms) then
    AField := lfOp
  else if InList(ANorm, AssetSynonyms) then
    AField := lfAsset
  else if InList(ANorm, QtySynonyms) then
    AField := lfQty
  else if InList(ANorm, PriceSynonyms) then
    AField := lfPrice
  else if InList(ANorm, PriceCurSynonyms) then
    AField := lfPriceCur
  else if InList(ANorm, FeeSynonyms) then
    AField := lfFee
  else if InList(ANorm, FeeCurSynonyms) then
    AField := lfFeeCur
  else
    Exit(False);
  Result := True;
end;

{ F1: строгая проверка UTF-8. }
function ValidateUtf8(const S: string): Boolean;
var
  I, N: Integer;
  B, B1, B2, B3: Byte;
begin
  I := 1;
  N := Length(S);
  while I <= N do
  begin
    B := Ord(S[I]);
    if B < $80 then
    begin
      Inc(I);
      Continue;
    end;
    if (B >= $C2) and (B <= $DF) then
    begin
      if I + 1 > N then Exit(False);
      B1 := Ord(S[I + 1]);
      if (B1 and $C0) <> $80 then Exit(False);
      Inc(I, 2);
    end
    else if (B >= $E0) and (B <= $EF) then
    begin
      if I + 2 > N then Exit(False);
      B1 := Ord(S[I + 1]);
      B2 := Ord(S[I + 2]);
      if B = $E0 then
      begin
        if (B1 < $A0) or (B1 > $BF) then Exit(False);
      end
      else if B = $ED then
      begin
        if (B1 < $80) or (B1 > $9F) then Exit(False);
      end
      else if (B1 < $80) or (B1 > $BF) then
        Exit(False);
      if (B2 and $C0) <> $80 then Exit(False);
      Inc(I, 3);
    end
    else if (B >= $F0) and (B <= $F4) then
    begin
      if I + 3 > N then Exit(False);
      B1 := Ord(S[I + 1]);
      B2 := Ord(S[I + 2]);
      B3 := Ord(S[I + 3]);
      if B = $F0 then
      begin
        if (B1 < $90) or (B1 > $BF) then Exit(False);
      end
      else if B = $F4 then
      begin
        if (B1 < $80) or (B1 > $8F) then Exit(False);
      end
      else if (B1 < $80) or (B1 > $BF) then
        Exit(False);
      if ((B2 and $C0) <> $80) or ((B3 and $C0) <> $80) then
        Exit(False);
      Inc(I, 4);
    end
    else
      Exit(False);
  end;
  Result := True;
end;

{ F2/F4: делит текст на записи RFC 4180, сохраняя исходный текст и номера
  физических строк. Окончания строк — CRLF или LF; одиночный CR — ошибка.
  Кавычка допустима только в начале поля; кавычка внутри неквотированного
  поля — отказ файла F2. }
function SplitRecords(const AContent: string; out ARecords: TCsvRecords;
  out AError: string): Boolean;
var
  I, N, StartPos, StartLine, Line: Integer;
  InQuotes, AtFieldStart: Boolean;
  C: Char;

  procedure AddRecord(const ARaw: string; ALine: Integer);
  begin
    SetLength(ARecords, Length(ARecords) + 1);
    ARecords[High(ARecords)].Raw := ARaw;
    ARecords[High(ARecords)].LineNo := ALine;
  end;

begin
  ARecords := nil;
  AError := '';
  N := Length(AContent);
  if N = 0 then
    Exit(True);
  I := 1;
  StartPos := 1;
  StartLine := 1;
  Line := 1;
  InQuotes := False;
  AtFieldStart := True;
  while I <= N do
  begin
    C := AContent[I];
    if InQuotes then
    begin
      if C = '"' then
      begin
        if (I < N) and (AContent[I + 1] = '"') then
          Inc(I)
        else
          InQuotes := False;
        Inc(I);
        Continue;
      end;
      if (C = #13) or (C = #10) then
      begin
        if C = #13 then
        begin
          if (I < N) and (AContent[I + 1] = #10) then
            Inc(I, 2)
          else
          begin
            AError := 'недопустимое окончание строк';
            Exit(False);
          end;
        end
        else
          Inc(I);
        Inc(Line);
        Continue;
      end;
      Inc(I);
      Continue;
    end;
    if C = '"' then
    begin
      if not AtFieldStart then
      begin
        AError := 'кавычка вне поля';
        Exit(False);
      end;
      InQuotes := True;
      AtFieldStart := False;
      Inc(I);
      Continue;
    end;
    if C = ',' then
    begin
      AtFieldStart := True;
      Inc(I);
      Continue;
    end;
    if (C = #13) or (C = #10) then
    begin
      AddRecord(Copy(AContent, StartPos, I - StartPos), StartLine);
      if C = #13 then
      begin
        if (I < N) and (AContent[I + 1] = #10) then
          Inc(I, 2)
        else
        begin
          AError := 'недопустимое окончание строк';
          Exit(False);
        end;
      end
      else
        Inc(I);
      Inc(Line);
      StartPos := I;
      StartLine := Line;
      AtFieldStart := True;
      Continue;
    end;
    AtFieldStart := False;
    Inc(I);
  end;
  if InQuotes then
  begin
    AError := 'незакрытая кавычка';
    Exit(False);
  end;
  if StartPos <= N then
    AddRecord(Copy(AContent, StartPos, N - StartPos + 1), StartLine);
  Result := True;
end;

function HasUnquotedChar(const S: string; ACh: Char): Boolean;
var
  I: Integer;
  InQuotes, AtFieldStart: Boolean;
begin
  InQuotes := False;
  AtFieldStart := True;
  I := 1;
  while I <= Length(S) do
  begin
    if InQuotes then
    begin
      if S[I] = '"' then
      begin
        if (I < Length(S)) and (S[I + 1] = '"') then
          Inc(I)
        else
          InQuotes := False;
      end;
    end
    else if S[I] = '"' then
    begin
      if not AtFieldStart then
        Exit(False);
      InQuotes := True;
      AtFieldStart := False;
    end
    else if S[I] = ',' then
      AtFieldStart := True
    else if (S[I] = #13) or (S[I] = #10) then
      AtFieldStart := True
    else if S[I] = ACh then
      Exit(True)
    else
      AtFieldStart := False;
    Inc(I);
  end;
  Result := False;
end;

type
  TStringArray = array of string;

{ Разбор одной записи через csvdocument (fcl-base). }
function ParseRecordCells(const ARecord: string): TStringArray;
var
  Doc: TCSVDocument;
  C: Integer;
begin
  Result := nil;
  if ARecord = '' then
    Exit;
  Doc := TCSVDocument.Create;
  try
    Doc.Delimiter := ',';
    Doc.QuoteChar := '"';
    Doc.CSVText := ARecord;
    if Doc.RowCount > 0 then
      for C := 0 to Doc.ColCount[0] - 1 do
      begin
        SetLength(Result, Length(Result) + 1);
        Result[High(Result)] := Doc.Cells[C, 0];
      end;
  finally
    Doc.Free;
  end;
end;

function CellAt(const ACells: TStringArray; AIndex: Integer): string;
begin
  if (AIndex >= 0) and (AIndex < Length(ACells)) then
    Result := ACells[AIndex]
  else
    Result := '';
end;

function DigitsOnly(const S: string; AStart, AEnd: Integer): Boolean;
var
  I: Integer;
begin
  if (AStart < 1) or (AEnd > Length(S)) or (AStart > AEnd) then
    Exit(False);
  for I := AStart to AEnd do
    if not (S[I] in ['0'..'9']) then
      Exit(False);
  Result := True;
end;

function Num2(const S: string; APos: Integer): Integer;
begin
  Result := (Ord(S[APos]) - 48) * 10 + (Ord(S[APos + 1]) - 48);
end;

function Num4(const S: string; APos: Integer): Integer;
begin
  Result := (Ord(S[APos]) - 48) * 1000 + (Ord(S[APos + 1]) - 48) * 100
    + (Ord(S[APos + 2]) - 48) * 10 + (Ord(S[APos + 3]) - 48);
end;

{ Грамматика даты раздела 3.5. }
function ParseDatePart(const S: string; out Y, M, D: Integer): Boolean;
var
  DT: TDateTime;
begin
  Result := False;
  if Length(S) = 10 then
  begin
    if (S[5] = '-') and (S[8] = '-') and DigitsOnly(S, 1, 4)
      and DigitsOnly(S, 6, 7) and DigitsOnly(S, 9, 10) then
    begin
      Y := Num4(S, 1);
      M := Num2(S, 6);
      D := Num2(S, 9);
    end
    else if (S[3] = '.') and (S[6] = '.') and DigitsOnly(S, 1, 2)
      and DigitsOnly(S, 4, 5) and DigitsOnly(S, 7, 10) then
    begin
      D := Num2(S, 1);
      M := Num2(S, 4);
      Y := Num4(S, 7);
    end
    else if (S[3] = '/') and (S[6] = '/') and DigitsOnly(S, 1, 2)
      and DigitsOnly(S, 4, 5) and DigitsOnly(S, 7, 10) then
    begin
      D := Num2(S, 1);
      M := Num2(S, 4);
      Y := Num4(S, 7);
    end
    else
      Exit;
  end
  else if Length(S) = 8 then
  begin
    if (S[3] = '-') and (S[6] = '-') and DigitsOnly(S, 1, 2)
      and DigitsOnly(S, 4, 5) and DigitsOnly(S, 7, 8) then
    begin
      Y := 2000 + Num2(S, 1);
      M := Num2(S, 4);
      D := Num2(S, 7);
    end
    else if (S[3] = '.') and (S[6] = '.') and DigitsOnly(S, 1, 2)
      and DigitsOnly(S, 4, 5) and DigitsOnly(S, 7, 8) then
    begin
      D := Num2(S, 1);
      M := Num2(S, 4);
      Y := 2000 + Num2(S, 7);
    end
    else if (S[3] = '/') and (S[6] = '/') and DigitsOnly(S, 1, 2)
      and DigitsOnly(S, 4, 5) and DigitsOnly(S, 7, 8) then
    begin
      D := Num2(S, 1);
      M := Num2(S, 4);
      Y := 2000 + Num2(S, 7);
    end
    else
      Exit;
  end
  else
    Exit;
  Result := TryEncodeDate(Y, M, D, DT);
end;

function ParseTimePart(const S: string; out H, Mi: Integer): Boolean;
var
  Sec: Integer;
  DT: TDateTime;
begin
  Result := False;
  if (Length(S) <> 5) and (Length(S) <> 8) then
    Exit;
  if (S[3] <> ':') then
    Exit;
  if not (DigitsOnly(S, 1, 2) and DigitsOnly(S, 4, 5)) then
    Exit;
  if (Length(S) = 8) and ((S[6] <> ':') or not DigitsOnly(S, 7, 8)) then
    Exit;
  H := Num2(S, 1);
  Mi := Num2(S, 4);
  if Length(S) = 8 then
    Sec := Num2(S, 7)
  else
    Sec := 0;
  Result := TryEncodeTime(H, Mi, Sec, 0, DT);
end;

{ V5/V8/V11: строгое десятичное число с точкой и ограничением масштаба. }
function ParseDecimal(const S: string; AMaxDecimals: Integer;
  out AValue: Int64): TDecimalParse;
var
  T, IntPart, FracPart: string;
  I, DotPos, Digit: Integer;
  Acc, Factor, Frac: Int64;
begin
  AValue := 0;
  T := Trim(S);
  if T = '' then
    Exit(dpInvalid);
  DotPos := Pos('.', T);
  if DotPos > 0 then
  begin
    if Pos('.', Copy(T, DotPos + 1, MaxInt)) > 0 then
      Exit(dpInvalid);
    IntPart := Copy(T, 1, DotPos - 1);
    FracPart := Copy(T, DotPos + 1, MaxInt);
    if (IntPart = '') or (FracPart = '') then
      Exit(dpInvalid);
    if Length(FracPart) > AMaxDecimals then
      Exit(dpTooManyDecimals);
  end
  else
  begin
    IntPart := T;
    FracPart := '';
  end;

  if not DigitsOnly(IntPart, 1, Length(IntPart)) then
    Exit(dpInvalid);
  if (FracPart <> '') and not DigitsOnly(FracPart, 1, Length(FracPart)) then
    Exit(dpInvalid);

  Factor := 1;
  for I := 1 to AMaxDecimals do
    Factor := Factor * 10;
  Acc := 0;
  for I := 1 to Length(IntPart) do
  begin
    Digit := Ord(IntPart[I]) - Ord('0');
    if Acc > (High(Int64) - Digit) div 10 then
      Exit(dpInvalid);
    Acc := Acc * 10 + Digit;
  end;
  if Acc > High(Int64) div Factor then
    Exit(dpInvalid);
  Acc := Acc * Factor;

  Frac := 0;
  for I := 1 to Length(FracPart) do
    Frac := Frac * 10 + Ord(FracPart[I]) - Ord('0');
  for I := Length(FracPart) + 1 to AMaxDecimals do
    Frac := Frac * 10;
  if Acc > High(Int64) - Frac then
    Exit(dpInvalid);
  AValue := Acc + Frac;
  Result := dpOk;
end;

function ParseOpKind(const S: string; out AKind: TOpKind): Boolean;
var
  L: string;
begin
  L := Utf8Lower(Trim(S));
  if InList(L, BuyTypes) then
  begin
    AKind := okBuy;
    Exit(True);
  end;
  if InList(L, SellTypes) then
  begin
    AKind := okSell;
    Exit(True);
  end;
  Result := False;
end;

procedure AddCsvIssue(var AIssues: TCsvImportIssues; ALineNo, AFieldCount: Integer;
  const ARawLine, ACode, AText: string);
begin
  SetLength(AIssues, Length(AIssues) + 1);
  AIssues[High(AIssues)].LineNo := ALineNo;
  AIssues[High(AIssues)].FieldCount := AFieldCount;
  AIssues[High(AIssues)].RawLine := ARawLine;
  AIssues[High(AIssues)].Code := ACode;
  AIssues[High(AIssues)].Text := AText;
end;

function IsDateLikeValue(const S: string): Boolean;
var
  SepPos, K: Integer;
  DatePart, InlineTime: string;
  Y, M, D, H, Mi: Integer;
begin
  SepPos := 0;
  for K := 1 to Length(S) do
    if S[K] in [' ', 'T', 't'] then
    begin
      SepPos := K;
      Break;
    end;
  if SepPos > 0 then
  begin
    DatePart := Copy(S, 1, SepPos - 1);
    InlineTime := Copy(S, SepPos + 1, MaxInt);
    if InlineTime = '' then
      Exit(False);
  end
  else
  begin
    DatePart := S;
    InlineTime := '';
  end;
  if not ParseDatePart(DatePart, Y, M, D) then
    Exit(False);
  if (InlineTime <> '') and not ParseTimePart(InlineTime, H, Mi) then
    Exit(False);
  Result := True;
end;

function IsNumberLikeValue(const S: string): Boolean;
var
  T: string;
  V: Int64;
begin
  T := S;
  if (T <> '') and (T[1] = '-') then
    T := Copy(T, 2, MaxInt);
  Result := ParseDecimal(T, 8, V) <> dpInvalid;
end;

function LooksLikeDataRow(const ARaw: string): Boolean;
var
  Cells: TStringArray;
  I: Integer;
  S: string;
begin
  Cells := ParseRecordCells(ARaw);
  for I := 0 to High(Cells) do
  begin
    S := Trim(Cells[I]);
    if S = '' then
      Continue;
    if IsDateLikeValue(S) or IsNumberLikeValue(S) then
      Exit(True);
  end;
  Result := False;
end;

function Refuse(out AResult: TCsvParseResult; const ACode, AText: string): Boolean;
begin
  AResult.Status := cpsFileRefused;
  AResult.RefusalCode := ACode;
  AResult.RefusalText := AText;
  Result := True;
end;

type
  THeaderMap = record
    Col: array[TLogicalField] of Integer;
    HeaderColCount: Integer;
    HasFee, HasFeeCur, HasTimeCol: Boolean;
  end;

{ Проверка строки данных по V1–V11 и R1–R2. }
function ParseDataRow(const ARec: TCsvRecord; const ACells: TStringArray;
  AFieldCount: Integer; const AMap: THeaderMap; const ACoins: TCoinRefs;
  AFileIndex: Integer; out ARow: TCsvParsedRow;
  out ACode, AText: string): Boolean;
var
  RequiredMissing: Boolean;
  RawCell, DateVal, DatePart, InlineTime, TimeVal, AssetVal,
    CurVal, FeeCell, OpText: string;
  SepPos, K, C: Integer;
  Y, M, D, HH, Mi, InlineHH, InlineMi: Integer;
  HasInlineTime: Boolean;
  Kind: TOpKind;
  Qty, Price, Fee: Int64;
  DP: TDecimalParse;
  Neg: Boolean;
  Body, L: string;
  CoinID: string;
  OccurredOn: string;
  F: TLogicalField;
begin
  Result := False;
  ACode := '';
  AText := '';
  ARow := Default(TCsvParsedRow);
  if AFieldCount <> AMap.HeaderColCount then
  begin
    ACode := 'V1';
    AText := 'число полей не равно числу колонок заголовка';
    Exit;
  end;

  { V2: обязательные поля не пусты. }
  RequiredMissing := False;
  for K := 0 to High(RequiredFields) do
  begin
    F := RequiredFields[K];
    if Trim(CellAt(ACells, AMap.Col[F])) = '' then
    begin
      ACode := 'V2';
      AText := Format(rsCsvEmptyRequired, [FieldTitles[F]]);
      RequiredMissing := True;
      Break;
    end;
  end;
  if RequiredMissing then
    Exit;

  { V3: дата по грамматике 3.5. }
  DateVal := Trim(CellAt(ACells, AMap.Col[lfDate]));
  SepPos := 0;
  for K := 1 to Length(DateVal) do
    if DateVal[K] in [' ', 'T', 't'] then
    begin
      SepPos := K;
      Break;
    end;
  InlineTime := '';
  if SepPos > 0 then
  begin
    DatePart := Copy(DateVal, 1, SepPos - 1);
    InlineTime := Copy(DateVal, SepPos + 1, MaxInt);
  end
  else
    DatePart := DateVal;
  if (SepPos > 0) and (InlineTime = '') then
  begin
    ACode := 'V3';
    AText := 'неверный формат даты и времени';
    Exit;
  end;
  if (SepPos > 0) and AMap.HasTimeCol then
  begin
    ACode := 'V3';
    AText := 'значение даты должно быть без времени при наличии колонки «Время»';
    Exit;
  end;
  if not ParseDatePart(DatePart, Y, M, D) then
  begin
    ACode := 'V3';
    AText := 'неверный формат даты';
    Exit;
  end;
  HasInlineTime := False;
  InlineHH := 0;
  InlineMi := 0;
  if InlineTime <> '' then
  begin
    if not ParseTimePart(InlineTime, InlineHH, InlineMi) then
    begin
      ACode := 'V3';
      AText := 'неверный формат времени в значении даты';
      Exit;
    end;
    HasInlineTime := True;
  end;

  { V4: тип операции. }
  OpText := Trim(CellAt(ACells, AMap.Col[lfOp]));
  if not ParseOpKind(OpText, Kind) then
  begin
    ACode := 'V4';
    AText := 'неизвестный тип операции';
    Exit;
  end;

  { V5–V7: количество. }
  RawCell := Trim(CellAt(ACells, AMap.Col[lfQty]));
  Neg := (RawCell <> '') and (RawCell[1] = '-');
  if Neg then
    Body := Copy(RawCell, 2, MaxInt)
  else
    Body := RawCell;
  DP := ParseDecimal(Body, 8, Qty);
  if DP = dpTooManyDecimals then
  begin
    ACode := 'V9';
    AText := 'количество: слишком много знаков после точки';
    Exit;
  end;
  if DP = dpInvalid then
  begin
    ACode := 'V5';
    AText := 'неверное количество';
    Exit;
  end;
  if Neg and (Kind = okBuy) then
  begin
    ACode := 'V6';
    AText := 'минус у количества допустим только в продаже';
    Exit;
  end;
  if Qty <= 0 then
  begin
    ACode := 'V7';
    AText := 'количество должно быть больше нуля';
    Exit;
  end;

  { V8–V9: цена. }
  RawCell := Trim(CellAt(ACells, AMap.Col[lfPrice]));
  if (RawCell <> '') and (RawCell[1] = '-') then
  begin
    ACode := 'V8';
    AText := 'цена не может быть отрицательной';
    Exit;
  end;
  DP := ParseDecimal(RawCell, 8, Price);
  if DP = dpTooManyDecimals then
  begin
    ACode := 'V9';
    AText := 'цена: слишком много знаков после точки';
    Exit;
  end;
  if DP = dpInvalid then
  begin
    ACode := 'V8';
    AText := 'неверное значение цены';
    Exit;
  end;

  { V10: отдельная колонка «Время». }
  if AMap.HasTimeCol then
  begin
    TimeVal := Trim(CellAt(ACells, AMap.Col[lfTime]));
    if TimeVal = '' then
    begin
      HH := 0;
      Mi := 0;
    end
    else if not ParseTimePart(TimeVal, HH, Mi) then
    begin
      ACode := 'V10';
      AText := 'неверный формат времени';
      Exit;
    end;
  end
  else if HasInlineTime then
  begin
    HH := InlineHH;
    Mi := InlineMi;
  end
  else
  begin
    HH := 0;
    Mi := 0;
  end;
  OccurredOn := Format('%.4d-%.2d-%.2d %.2d:%.2d', [Y, M, D, HH, Mi]);

  { V11: комиссия. Комиссия сверх 4 знаков — V9 (общее правило масштаба). }
  Fee := 0;
  if AMap.HasFee then
  begin
    FeeCell := Trim(CellAt(ACells, AMap.Col[lfFee]));
    if FeeCell <> '' then
    begin
      if FeeCell[1] = '-' then
      begin
        ACode := 'V11';
        AText := 'комиссия не может быть отрицательной';
        Exit;
      end;
      DP := ParseDecimal(FeeCell, 4, Fee);
      if DP = dpTooManyDecimals then
      begin
        ACode := 'V9';
        AText := 'комиссия: слишком много знаков после точки';
        Exit;
      end;
      if DP = dpInvalid then
      begin
        ACode := 'V11';
        AText := 'неверное значение комиссии';
        Exit;
      end;
    end;
  end;

  { R1: актив по symbol. }
  AssetVal := Trim(CellAt(ACells, AMap.Col[lfAsset]));
  L := Utf8Lower(AssetVal);
  K := 0;
  CoinID := '';
  for C := 0 to High(ACoins) do
    if Utf8Lower(ACoins[C].Symbol) = L then
    begin
      Inc(K);
      CoinID := ACoins[C].ID;
    end;
  if K = 0 then
  begin
    ACode := 'R1';
    AText := 'монеты нет в справочнике';
    Exit;
  end;
  if K > 1 then
  begin
    ACode := 'R1';
    AText := 'символ неоднозначен';
    Exit;
  end;

  { R2: валюта цены. }
  CurVal := Trim(CellAt(ACells, AMap.Col[lfPriceCur]));
  L := Utf8Lower(CurVal);
  if (L <> 'usd') and (L <> 'usdt') then
  begin
    ACode := 'R2';
    AText := 'валюта не поддерживается';
    Exit;
  end;

  ARow.LineNo := ARec.LineNo;
  ARow.FileIndex := AFileIndex;
  ARow.RawLine := ARec.Raw;
  ARow.FieldCount := AFieldCount;
  ARow.OccurredOn := OccurredOn;
  ARow.Kind := Kind;
  ARow.CoinID := CoinID;
  ARow.Qty := Qty;
  ARow.Price := Price;
  ARow.Fee := Fee;
  ARow.CurID := DefaultBaseCur;
  ARow.BaseCurID := DefaultBaseCur;
  ARow.Rate := OneRate;
  Result := True;
end;

function ParseCsvImportFile(const APath: string; const ACoins: TCoinRefs): TCsvParseResult;
var
  FS: TFileStream;
  Raw, Content, HeaderRaw, Norm, Missing, IssueText: string;
  Records: TCsvRecords;
  HeaderCells, Cells: TStringArray;
  HeaderColCount, I, C: Integer;
  FieldCol: array[TLogicalField] of Integer;
  DuplicateField: array[TLogicalField] of Boolean;
  MatchedHeaderField: array of Boolean;
  DupFields: string;
  F: TLogicalField;
  Map: THeaderMap;
  Rec: TCsvRecord;
  FieldCount: Integer;
  RecIndex: Integer;
  RequiredMissing, AnyMatched: Boolean;
  FeeCell: string;
  ACode, AText: string;
  Row: TCsvParsedRow;
begin
  Result := Default(TCsvParseResult);
  Raw := '';
  try
    FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      if FS.Size > 0 then
      begin
        SetLength(Raw, FS.Size);
        FS.ReadBuffer(Raw[1], FS.Size);
      end;
    finally
      FS.Free;
    end;
  except
    on E: Exception do
    begin
      Refuse(Result, '', Format(rsCsvReadError, [E.Message]));
      Exit;
    end;
  end;

  if not ValidateUtf8(Raw) then
  begin
    Refuse(Result, 'F1', 'кодировка файла не UTF-8');
    Exit;
  end;
  Content := StripBom(Raw);

  if not SplitRecords(Content, Records, IssueText) then
  begin
    Refuse(Result, 'F2', IssueText);
    Exit;
  end;

  if (Length(Records) = 0) or (Records[0].Raw = '') then
  begin
    Refuse(Result, 'F3', 'файл без заголовка');
    Exit;
  end;

  HeaderRaw := Records[0].Raw;

  if HasUnquotedChar(HeaderRaw, ';') and not HasUnquotedChar(HeaderRaw, ',') then
  begin
    Refuse(Result, 'F2', 'разделитель полей должен быть запятой');
    Exit;
  end;

  HeaderCells := ParseRecordCells(HeaderRaw);
  HeaderColCount := Length(HeaderCells);
  if HeaderColCount = 0 then
  begin
    Refuse(Result, 'F3', 'файл без заголовка');
    Exit;
  end;

  AnyMatched := False;
  for F := Low(TLogicalField) to High(TLogicalField) do
  begin
    FieldCol[F] := -1;
    DuplicateField[F] := False;
  end;
  MatchedHeaderField := nil;
  SetLength(MatchedHeaderField, HeaderColCount);
  for C := 0 to HeaderColCount - 1 do
  begin
    Norm := NormalizeHeader(HeaderCells[C]);
    MatchedHeaderField[C] := SynonymField(Norm, F);
    if MatchedHeaderField[C] then
    begin
      AnyMatched := True;
      if FieldCol[F] >= 0 then
        DuplicateField[F] := True
      else
        FieldCol[F] := C;
    end;
  end;

  RequiredMissing := False;
  for I := 0 to High(RequiredFields) do
    if FieldCol[RequiredFields[I]] < 0 then
      RequiredMissing := True;
  if RequiredMissing and (not AnyMatched) and LooksLikeDataRow(HeaderRaw) then
  begin
    Refuse(Result, 'F3', 'файл без заголовка');
    Exit;
  end;

  if RequiredMissing then
  begin
    Missing := '';
    for I := 0 to High(RequiredFields) do
      if FieldCol[RequiredFields[I]] < 0 then
      begin
        if Missing <> '' then
          Missing := Missing + ', ';
        Missing := Missing + FieldTitles[RequiredFields[I]];
      end;
    Refuse(Result, 'F5', Format(rsCsvMissingFields, [Missing]));
    Exit;
  end;

  for C := 0 to HeaderColCount - 1 do
    if not MatchedHeaderField[C] then
    begin
      Norm := NormalizeHeader(HeaderCells[C]);
      if (Pos('комисси', Norm) > 0) or (Pos('fee', Norm) > 0) then
      begin
        Refuse(Result, 'F6',
          Format(rsCsvFeeColumnUnsupported, [Trim(HeaderCells[C])]));
        Exit;
      end;
    end;

  DupFields := '';
  for F := Low(TLogicalField) to High(TLogicalField) do
    if DuplicateField[F] then
    begin
      if DupFields <> '' then
        DupFields := DupFields + ', ';
      DupFields := DupFields + FieldTitles[F];
    end;
  if DupFields <> '' then
  begin
    Refuse(Result, 'H3', Format(rsCsvDuplicateField, [DupFields]));
    Exit;
  end;

  for F := Low(TLogicalField) to High(TLogicalField) do
    Map.Col[F] := FieldCol[F];
  Map.HeaderColCount := HeaderColCount;
  Map.HasFee := FieldCol[lfFee] >= 0;
  Map.HasFeeCur := FieldCol[lfFeeCur] >= 0;
  Map.HasTimeCol := FieldCol[lfTime] >= 0;
  Result.HeaderLine := StripBom(HeaderRaw);
  Result.HeaderColCount := HeaderColCount;

  RecIndex := 0;
  for I := 1 to High(Records) do
  begin
    Rec := Records[I];
    if Rec.Raw = '' then
      Continue;
    Cells := ParseRecordCells(Rec.Raw);
    FieldCount := Length(Cells);

    { F7: проверяется до правил строки. }
    if Map.HasFeeCur then
    begin
      FeeCell := Trim(CellAt(Cells, Map.Col[lfFeeCur]));
      if (FeeCell <> '') and (Utf8Lower(FeeCell) <> 'usd') then
      begin
        Refuse(Result, 'F7', 'валюта комиссии должна быть USD');
        Exit;
      end;
    end;

    if not ParseDataRow(Rec, Cells, FieldCount, Map, ACoins, RecIndex,
      Row, ACode, AText) then
    begin
      AddCsvIssue(Result.Issues, Rec.LineNo, FieldCount, Rec.Raw, ACode, AText);
      Continue;
    end;

    SetLength(Result.Rows, Length(Result.Rows) + 1);
    Result.Rows[High(Result.Rows)] := Row;
    Inc(RecIndex);
  end;

  if (Length(Result.Rows) = 0) and (Length(Result.Issues) = 0) then
  begin
    Refuse(Result, 'F3', 'файл без строк данных');
    Exit;
  end;

  Result.Status := cpsParsed;
end;

function CsvFailedPath(const APath: string): string;
var
  Dir, Name: string;
begin
  Dir := ExtractFileDir(APath);
  Name := ChangeFileExt(ExtractFileName(APath), '') + '-failed.csv';
  if Dir <> '' then
    Result := IncludeTrailingPathDelimiter(Dir) + Name
  else
    Result := Name;
end;

function QuoteCsvField(const S: string): string;
var
  Need: Boolean;
  I: Integer;
begin
  Need := False;
  for I := 1 to Length(S) do
    if S[I] in [',', '"', #13, #10] then
    begin
      Need := True;
      Break;
    end;
  if Need then
    Result := '"' + StringReplace(S, '"', '""', [rfReplaceAll]) + '"'
  else
    Result := S;
end;

procedure WriteCsvFailedFile(const APath, AHeaderLine: string;
  AHeaderColCount: Integer; const AIssues: TCsvImportIssues;
  out AFailedPath: string);
var
  FS: TFileStream;
  Bom: array[0..2] of Byte = ($EF, $BB, $BF);
  CRLF: string = #13#10;
  I, Pad: Integer;
  Line: string;

  procedure WriteText(const S: string);
  begin
    if S <> '' then
      FS.WriteBuffer(S[1], Length(S));
  end;

begin
  AFailedPath := CsvFailedPath(APath);
  FS := TFileStream.Create(AFailedPath, fmCreate);
  try
    FS.WriteBuffer(Bom, SizeOf(Bom));
    WriteText(AHeaderLine + rsCsvErrorHeaderSuffix + CRLF);
    for I := 0 to High(AIssues) do
    begin
      Line := AIssues[I].RawLine;
      Pad := AHeaderColCount - AIssues[I].FieldCount;
      if Pad > 0 then
        Line := Line + StringOfChar(',', Pad);
      Line := Line + ',' + QuoteCsvField(AIssues[I].Code + ': ' + AIssues[I].Text);
      WriteText(Line + CRLF);
    end;
  finally
    FS.Free;
  end;
end;

function ScaledQtyText(AValue: Int64): string;
var
  IntPart, Frac: Int64;
  FracS: string;
  I: Integer;
begin
  IntPart := AValue div ScaleQty;
  Frac := AValue mod ScaleQty;
  if Frac < 0 then
  begin
    Frac := -Frac;
    Result := '-' + IntToStr(-IntPart);
  end
  else
    Result := IntToStr(IntPart);
  if Frac = 0 then
    Exit;
  FracS := IntToStr(Frac);
  while Length(FracS) < 8 do
    FracS := '0' + FracS;
  I := Length(FracS);
  while (I > 0) and (FracS[I] = '0') do
    Dec(I);
  Result := Result + '.' + Copy(FracS, 1, I);
end;

end.
