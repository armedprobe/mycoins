unit CoreApp;

{$mode objfpc}{$H+}{$codepage utf8}

{ Фасад приложения: координация хранилища (CoreStore), расчёта (CoreCalc) и
  валидации инвариантов модели (spec/2-model.md). Без LCL. }

interface

uses
  Classes, SysUtils, DateUtils,
  {$IFDEF UNIX}
  BaseUnix,
  {$ENDIF}
  CoreTypes, CoreStore, CoreCalc, CoreCoinList,
  CoreCsvImport;

type
  TFileOpOutcome = (fooOk, fooError, fooOverwriteNeeded);

  TFileOpResult = record
    Outcome: TFileOpOutcome;
    Message: string;
  end;

  TCoreApp = class
  private
    FStore: TStore;
    FCurrentPath: string;
    function FilterPurchases(APortfolioID: Int64; const ASrc: TPurchases): TPurchases;
    function FilterSales(APortfolioID: Int64; const ASrc: TSales): TSales;
    procedure ValidatePurchase(const P: TPurchase; AIsEdit: Boolean);
    procedure ValidateSale(const S: TSale; const APicks: TLotPicks);
    procedure ValidateRefs(const ACoinID, ACurID, ABaseCurID: string; APortfolioID: Int64);
    function ParseInt64(const S: string; ADefault: Int64): Int64;
    function ParseDouble(const S: string; ADefault: Double): Double;
    function MakeTempPathNear(const APath: string): string;
    function CopyFileBytes(const ASrc, ADst: string; out AErr: string): Boolean;
    function ReplaceWithTemp(const ATemp, ATarget: string; out AErr: string): Boolean;
    function ReopenSource(const ASrc, AOrigErr: string): string;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Open(const APath: string);
    procedure Close;
    function OpenExisting(const APath: string): TFileOpResult;
    function CreateNew(const APath: string; AOverwrite: Boolean): TFileOpResult;
    function CopyDb(const APath: string; AOverwrite: Boolean): TFileOpResult;
    function MoveDb(const APath: string; AOverwrite: Boolean): TFileOpResult;

    property CurrentPath: string read FCurrentPath;

    { Справочники }
    function ListPortfolios: TPortfolios;
    function ListCurrencies: TCurRefs;
    function ListCoins: TCoinRefs;
    function DefaultPortfolioID: Int64;

    { Позиции }
    function GetPositions(const APortfolioID: Int64; const ABaseCurID: string): TPositionRows;

    { Настройки }
    function GetVsCurrency: string;
    procedure SetVsCurrency(const ACurID: string);
    function GetCalcCurrency: string;
    procedure SetCalcCurrency(const ACurID: string);
    function GetPortfolioID: Int64;   // 0 = «Все»
    procedure SetPortfolioID(AID: Int64);
    function GetSmallBalanceThreshold: Double;
    procedure SetSmallBalanceThreshold(AValue: Double);
    function GetHideSmallBalances: Boolean;
    procedure SetHideSmallBalances(AValue: Boolean);

    { Операции }
    procedure SaveBuy(const P: TPurchase; out AID: Int64);
    procedure SaveSell(const S: TSale; const APicks: TLotPicks; out AID: Int64);
    procedure DeleteOp(AKind: TOpKind; AID: Int64);
    function GetPurchase(AID: Int64; out P: TPurchase): Boolean;
    function GetSale(AID: Int64; out S: TSale; out APicks: TLotPicks): Boolean;

    { Партии для диалога продажи }
    function GetLotOptions(const APortfolioID: Int64; const ACoinID, ABaseCurID: string;
      AOnOrBefore: string; AExcludeSaleID: Int64): TLotOptions;

    { Котировки и курсы }
    function GetQuote(const ACoinID, ACurID: string; out APrice: Int64): Boolean;
    procedure SetQuote(const ACoinID, ACurID: string; APrice: Int64);
    function GetFxRate(const ACurID, ABaseCurID: string; out ARate: Int64): Boolean;
    procedure SetFxRate(const ACurID, ABaseCurID: string; ARate: Int64);
    function GetLastFxFetchedAt: string;
    function ImportCoins(const ALoaded: TCoinRefs): Integer;

    { Импорт сделок из CSV (раздел 5 ТЗ): шаги 7–8 и запись файла ошибок. }
    procedure ImportCsv(const APath: string; APortfolioID: Int64;
      out AResult: TCsvImportResult);
  end;

implementation

resourcestring
  rsFileNotOpen = 'База данных не открыта';
  rsFilePathRequired = 'Не указан путь к файлу базы данных';
  rsFileNotFound = 'Файл базы данных не найден: %s';
  rsNotMycoinsDb = 'Файл не является базой данных mycoins: %s (%s)';
  rsFileAlreadyOpen = 'Файл базы данных уже открыт: %s';
  rsOverwriteNeeded = 'Файл уже существует: %s';
  rsFileOpError = 'Ошибка операции с файлом %s: %s';
  rsMoveFailed = 'Не удалось перенести файл %s в %s';
  rsMoveVerifyFailed = 'Копия базы данных %s не прошла проверку: %s';
  rsMoveLeftover = 'Исходный файл не удалось удалить: %s';
  rsReopenFailed = '%s; не удалось снова открыть исходную базу %s: %s';
  rsQtyMustBePositive = 'Количество покупки должно быть больше нуля';
  rsPriceNotNegative = 'Цена не может быть отрицательной';
  rsRateMustBePositive = 'Курс должен быть больше нуля';
  rsFeeNotNegative = 'Комиссия не может быть отрицательной';
  rsLotUsedEdit = 'Партия участвует в списании — правка невозможна';
  rsSaleQtyMustBePositive = 'Количество продажи должно быть больше нуля';
  rsNoLotsSelected = 'Не выбраны партии для списания';
  rsDeductMustBePositive = 'Списываемое количество должно быть больше нуля';
  rsLotNotFound = 'Партия #%d не найдена';
  rsLotWrongCoin = 'Партия другой монеты';
  rsLotWrongBase = 'Партия в другой базовой валюте';
  rsLotWrongPortfolio = 'Партия из другого портфеля';
  rsLotAfterSale = 'Партия позже продажи';
  rsDeductExceeds = 'Списание превышает остаток партии';
  rsDeductSumMismatch = 'Сумма списаний не равна количеству продажи';
  rsLotUsedDelete = 'Партия участвует в списании — удаление невозможно';
  rsCoinNotInRef = 'Монеты нет в справочнике';
  rsCurUnknown = 'Неизвестная валюта';
  rsPortfolioNotFound = 'Портфель не найден';
  rsBaseCurFixed = 'Базовая валюта учёта фиксирована как usd';
  rsBaseCurRateOne = 'Для базовой валюты курс равен 1';
  rsCalcCurUnknown = 'Валюта расчёта должна быть usd или byn';
  rsSalePriceNotNegative = 'Цена продажи не может быть отрицательной';
  rsSaleFeeNotNegative = 'Комиссия продажи не может быть отрицательной';
  rsSaleRateMustBePositive = 'Курс продажи должен быть больше нуля';
  rsSaleDateRequired = 'Не указана дата продажи';
  rsDeductDuplicate = 'Партия указана в списании дважды';
  rsBadDateTime = 'Неверная дата и время сделки';
  rsCsvPortfolioRequired = 'Выберите портфель для импорта';
  rsCsvInsufficientBalance = 'недостаточно остатка: не хватает %s';

{ TCoreApp }

function IsDigits(const S: string): Boolean;
var
  I: Integer;
begin
  if S = '' then
    Exit(False);
  for I := 1 to Length(S) do
    if not (S[I] in ['0'..'9']) then
      Exit(False);
  Result := True;
end;

function ValidOccurredOn(const S: string): Boolean;
var
  Y, M, D, H, Mi: Integer;
  DT: TDateTime;
begin
  Result := False;
  if (Length(S) <> 16) or (S[5] <> '-') or (S[8] <> '-')
    or (S[11] <> ' ') or (S[14] <> ':') then
    Exit;
  if not (IsDigits(Copy(S, 1, 4)) and IsDigits(Copy(S, 6, 2))
    and IsDigits(Copy(S, 9, 2)) and IsDigits(Copy(S, 12, 2))
    and IsDigits(Copy(S, 15, 2))) then
    Exit;
  Y := StrToInt(Copy(S, 1, 4));
  M := StrToInt(Copy(S, 6, 2));
  D := StrToInt(Copy(S, 9, 2));
  H := StrToInt(Copy(S, 12, 2));
  Mi := StrToInt(Copy(S, 15, 2));
  if not TryEncodeDate(Y, M, D, DT) then
    Exit;
  if not TryEncodeTime(H, Mi, 0, 0, DT) then
    Exit;
  Result := True;
end;

function UtcNowIso: string;
begin
  Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss"Z"',
    LocalTimeToUniversal(Now));
end;

function TCoreApp.ParseInt64(const S: string; ADefault: Int64): Int64;
begin
  if not TryStrToInt64(S, Result) then
    Result := ADefault;
end;

function TCoreApp.ParseDouble(const S: string; ADefault: Double): Double;
begin
  if not TryStrToFloat(S, Result) then
    Result := ADefault;
end;

function SameVolume(const A, B: string): Boolean;
{$IFDEF UNIX}
var
  SA, SB: Stat;
  DA, DB: string;
{$ENDIF}
begin
{$IFDEF UNIX}
  DA := ExtractFileDir(ExpandFileName(A));
  DB := ExtractFileDir(ExpandFileName(B));
  if (DA = '') or (DB = '') then
    Exit(False);
  if fpStat(PChar(DA), SA) <> 0 then
    Exit(False);
  if fpStat(PChar(DB), SB) <> 0 then
    Exit(False);
  Result := SA.st_dev = SB.st_dev;
{$ELSE}
  Result := SameText(ExtractFileDrive(ExpandFileName(A)),
    ExtractFileDrive(ExpandFileName(B)));
{$ENDIF}
end;

function TCoreApp.MakeTempPathNear(const APath: string): string;
var
  I: Integer;
begin
  I := 1;
  repeat
    Result := APath + '.tmp' + IntToStr(I);
    Inc(I);
  until not FileExists(Result);
end;

function TCoreApp.CopyFileBytes(const ASrc, ADst: string;
  out AErr: string): Boolean;
var
  SrcFS, DstFS: TFileStream;
  Buf: array [0..65535] of Byte;
  N: Integer;
begin
  Result := False;
  AErr := '';
  try
    SrcFS := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
  except
    on E: Exception do
    begin
      AErr := E.Message;
      Exit;
    end;
  end;
  try
    try
      DstFS := TFileStream.Create(ADst, fmCreate);
    except
      on E: Exception do
      begin
        AErr := E.Message;
        Exit;
      end;
    end;
    try
      repeat
        N := SrcFS.Read(Buf, SizeOf(Buf));
        if N > 0 then
          DstFS.WriteBuffer(Buf, N);
      until N = 0;
      Result := True;
    except
      on E: Exception do
        AErr := E.Message;
    end;
    DstFS.Free;
  finally
    SrcFS.Free;
  end;
end;

function TCoreApp.ReplaceWithTemp(const ATemp, ATarget: string;
  out AErr: string): Boolean;
begin
  Result := False;
  AErr := '';
  if FileExists(ATarget) then
  begin
    if not DeleteFile(ATarget) then
    begin
      AErr := 'не удалось удалить существующий файл';
      Exit;
    end;
  end;
  if not RenameFile(ATemp, ATarget) then
  begin
    AErr := 'не удалось переименовать файл';
    Exit;
  end;
  Result := True;
end;

function TCoreApp.ReopenSource(const ASrc, AOrigErr: string): string;
begin
  Result := AOrigErr;
  try
    FStore.Open(ASrc);
  except
    on E: Exception do
      Result := Format(rsReopenFailed, [AOrigErr, ASrc, E.Message]);
  end;
end;

constructor TCoreApp.Create;
begin
  inherited Create;
  FStore := TStore.Create;
  FCurrentPath := '';
end;

destructor TCoreApp.Destroy;
begin
  FStore.Free;
  inherited Destroy;
end;

procedure TCoreApp.Open(const APath: string);
var
  Res: TFileOpResult;
begin
  if Trim(APath) = '' then
    raise EAppError.Create(rsFilePathRequired);
  if FileExists(ExpandFileName(APath)) then
    Res := OpenExisting(APath)
  else
    Res := CreateNew(APath, False);
  if Res.Outcome <> fooOk then
    raise EAppError.Create(Res.Message);
end;

procedure TCoreApp.Close;
begin
  FStore.Close;
  FCurrentPath := '';
end;

function TCoreApp.OpenExisting(const APath: string): TFileOpResult;
var
  P, Err: string;
  NewStore: TStore;
begin
  Result := Default(TFileOpResult);
  if Trim(APath) = '' then
  begin
    Result.Outcome := fooError;
    Result.Message := rsFilePathRequired;
    Exit;
  end;
  P := ExpandFileName(APath);
  if not FileExists(P) then
  begin
    Result.Outcome := fooError;
    Result.Message := Format(rsFileNotFound, [P]);
    Exit;
  end;
  if (FCurrentPath <> '') and SameFileName(P, FCurrentPath) then
  begin
    Result.Outcome := fooOk;
    Exit;
  end;
  if not IsMycoinsDb(P, Err) then
  begin
    Result.Outcome := fooError;
    Result.Message := Format(rsNotMycoinsDb, [P, Err]);
    Exit;
  end;
  NewStore := TStore.Create;
  try
    try
      NewStore.Open(P);
    except
      on E: Exception do
      begin
        NewStore.Free;
        Result.Outcome := fooError;
        Result.Message := Format(rsFileOpError, [P, E.Message]);
        Exit;
      end;
    end;
  except
    NewStore.Free;
    raise;
  end;
  FStore.Close;
  FStore.Free;
  FStore := NewStore;
  FCurrentPath := P;
  Result.Outcome := fooOk;
end;

function TCoreApp.CreateNew(const APath: string;
  AOverwrite: Boolean): TFileOpResult;
var
  P, Tmp, Err: string;
  NewStore: TStore;
begin
  Result := Default(TFileOpResult);
  if Trim(APath) = '' then
  begin
    Result.Outcome := fooError;
    Result.Message := rsFilePathRequired;
    Exit;
  end;
  P := ExpandFileName(APath);
  if (FCurrentPath <> '') and SameFileName(P, FCurrentPath) then
  begin
    Result.Outcome := fooError;
    Result.Message := Format(rsFileAlreadyOpen, [P]);
    Exit;
  end;
  if FileExists(P) and not AOverwrite then
  begin
    Result.Outcome := fooOverwriteNeeded;
    Result.Message := Format(rsOverwriteNeeded, [P]);
    Exit;
  end;
  Tmp := MakeTempPathNear(P);
  NewStore := TStore.Create;
  try
    try
      NewStore.Open(Tmp);
      NewStore.Close;
    except
      on E: Exception do
      begin
        NewStore.Free;
        if FileExists(Tmp) then
          DeleteFile(Tmp);
        Result.Outcome := fooError;
        Result.Message := Format(rsFileOpError, [P, E.Message]);
        Exit;
      end;
    end;
    if not ReplaceWithTemp(Tmp, P, Err) then
    begin
      NewStore.Free;
      if FileExists(Tmp) then
        DeleteFile(Tmp);
      Result.Outcome := fooError;
      Result.Message := Format(rsFileOpError, [P, Err]);
      Exit;
    end;
    try
      NewStore.Open(P);
    except
      on E: Exception do
      begin
        NewStore.Free;
        Result.Outcome := fooError;
        Result.Message := Format(rsFileOpError, [P, E.Message]);
        Exit;
      end;
    end;
  except
    NewStore.Free;
    raise;
  end;
  FStore.Close;
  FStore.Free;
  FStore := NewStore;
  FCurrentPath := P;
  Result.Outcome := fooOk;
end;

function TCoreApp.CopyDb(const APath: string;
  AOverwrite: Boolean): TFileOpResult;
var
  P, Tmp, Err: string;
begin
  Result := Default(TFileOpResult);
  if FCurrentPath = '' then
  begin
    Result.Outcome := fooError;
    Result.Message := rsFileNotOpen;
    Exit;
  end;
  if Trim(APath) = '' then
  begin
    Result.Outcome := fooError;
    Result.Message := rsFilePathRequired;
    Exit;
  end;
  P := ExpandFileName(APath);
  if SameFileName(P, FCurrentPath) then
  begin
    Result.Outcome := fooError;
    Result.Message := Format(rsFileAlreadyOpen, [P]);
    Exit;
  end;
  if FileExists(P) and not AOverwrite then
  begin
    Result.Outcome := fooOverwriteNeeded;
    Result.Message := Format(rsOverwriteNeeded, [P]);
    Exit;
  end;
  Tmp := MakeTempPathNear(P);
  if not FStore.SnapshotTo(Tmp, Err) then
  begin
    if FileExists(Tmp) then
      DeleteFile(Tmp);
    Result.Outcome := fooError;
    Result.Message := Format(rsFileOpError, [P, Err]);
    Exit;
  end;
  if not IsMycoinsDb(Tmp, Err) then
  begin
    DeleteFile(Tmp);
    Result.Outcome := fooError;
    Result.Message := Format(rsMoveVerifyFailed, [P, Err]);
    Exit;
  end;
  if not ReplaceWithTemp(Tmp, P, Err) then
  begin
    if FileExists(Tmp) then
      DeleteFile(Tmp);
    Result.Outcome := fooError;
    Result.Message := Format(rsFileOpError, [P, Err]);
    Exit;
  end;
  Result.Outcome := fooOk;
end;

function TCoreApp.MoveDb(const APath: string;
  AOverwrite: Boolean): TFileOpResult;
var
  P, Src, Tmp, Err, Leftover: string;
begin
  Result := Default(TFileOpResult);
  if FCurrentPath = '' then
  begin
    Result.Outcome := fooError;
    Result.Message := rsFileNotOpen;
    Exit;
  end;
  if Trim(APath) = '' then
  begin
    Result.Outcome := fooError;
    Result.Message := rsFilePathRequired;
    Exit;
  end;
  P := ExpandFileName(APath);
  Src := FCurrentPath;
  if SameFileName(P, Src) then
  begin
    Result.Outcome := fooError;
    Result.Message := Format(rsFileAlreadyOpen, [P]);
    Exit;
  end;
  if FileExists(P) and not AOverwrite then
  begin
    Result.Outcome := fooOverwriteNeeded;
    Result.Message := Format(rsOverwriteNeeded, [P]);
    Exit;
  end;
  if not FileExists(Src) then
  begin
    Result.Outcome := fooError;
    Result.Message := Format(rsFileNotFound, [Src]);
    Exit;
  end;
  Leftover := '';
  FStore.Close;
  if SameVolume(Src, P) then
  begin
    if FileExists(P) then
      if not DeleteFile(P) then
      begin
        Result.Outcome := fooError;
        Result.Message := ReopenSource(Src,
          Format(rsFileOpError, [P, 'не удалось удалить существующий файл']));
        Exit;
      end;
    if not RenameFile(Src, P) then
    begin
      Result.Outcome := fooError;
      Result.Message := ReopenSource(Src,
        Format(rsMoveFailed, [Src, P]));
      Exit;
    end;
  end
  else
  begin
    Tmp := MakeTempPathNear(P);
    if not CopyFileBytes(Src, Tmp, Err) then
    begin
      if FileExists(Tmp) then
        DeleteFile(Tmp);
      Result.Outcome := fooError;
      Result.Message := ReopenSource(Src,
        Format(rsFileOpError, [P, Err]));
      Exit;
    end;
    if not IsMycoinsDb(Tmp, Err) then
    begin
      DeleteFile(Tmp);
      Result.Outcome := fooError;
      Result.Message := ReopenSource(Src,
        Format(rsMoveVerifyFailed, [P, Err]));
      Exit;
    end;
    if not ReplaceWithTemp(Tmp, P, Err) then
    begin
      if FileExists(Tmp) then
        DeleteFile(Tmp);
      Result.Outcome := fooError;
      Result.Message := ReopenSource(Src,
        Format(rsFileOpError, [P, Err]));
      Exit;
    end;
    if not DeleteFile(Src) then
      Leftover := Src;
  end;
  try
    FStore.Open(P);
  except
    on E: Exception do
    begin
      Result.Outcome := fooError;
      if FileExists(Src) then
        Result.Message := ReopenSource(Src,
          Format(rsFileOpError, [P, E.Message]))
      else
        Result.Message := Format(rsFileOpError, [P, E.Message]);
      Exit;
    end;
  end;
  FCurrentPath := P;
  Result.Outcome := fooOk;
  if Leftover <> '' then
    Result.Message := Format(rsMoveLeftover, [Leftover]);
end;

{ Справочники }

function TCoreApp.ListPortfolios: TPortfolios;
begin
  Result := FStore.ListPortfolios;
end;

function TCoreApp.ListCurrencies: TCurRefs;
begin
  Result := FStore.ListCurrencies;
end;

function TCoreApp.ListCoins: TCoinRefs;
begin
  Result := FStore.ListCoins;
end;

function TCoreApp.DefaultPortfolioID: Int64;
var
  P: TPortfolio;
begin
  if FStore.GetPortfolioByName(DefaultPortfolioName, P) then
    Result := P.ID
  else
    Result := 0;
end;

{ Настройки }

function TCoreApp.GetVsCurrency: string;
begin
  Result := FStore.GetSetting(SettingVsCurrency, DefaultBaseCur);
end;

procedure TCoreApp.SetVsCurrency(const ACurID: string);
begin
  if ACurID <> DefaultBaseCur then
    raise EAppError.Create(rsBaseCurFixed);
  FStore.SetSetting(SettingVsCurrency, DefaultBaseCur);
end;

function IsCalcCurrency(const ACurID: string): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(CalcCurrencies) do
    if CalcCurrencies[I] = ACurID then
      Exit(True);
  Result := False;
end;

function TCoreApp.GetCalcCurrency: string;
begin
  Result := FStore.GetSetting(SettingCalcCur, DefaultCalcCur);
  if not IsCalcCurrency(Result) then
    Result := DefaultCalcCur;
end;

procedure TCoreApp.SetCalcCurrency(const ACurID: string);
begin
  if not IsCalcCurrency(ACurID) then
    raise EAppError.Create(rsCalcCurUnknown);
  FStore.SetSetting(SettingCalcCur, ACurID);
end;

function TCoreApp.GetPortfolioID: Int64;
begin
  Result := ParseInt64(FStore.GetSetting(SettingPortfolioID, '0'), 0);
end;

procedure TCoreApp.SetPortfolioID(AID: Int64);
begin
  FStore.SetSetting(SettingPortfolioID, IntToStr(AID));
end;

function TCoreApp.GetSmallBalanceThreshold: Double;
begin
  Result := ParseDouble(FStore.GetSetting(SettingSmallBalance, FloatToStr(DefaultSmallBalance)),
    DefaultSmallBalance);
end;

procedure TCoreApp.SetSmallBalanceThreshold(AValue: Double);
begin
  FStore.SetSetting(SettingSmallBalance, FloatToStr(AValue));
end;

function TCoreApp.GetHideSmallBalances: Boolean;
begin
  Result := FStore.GetSetting(SettingHideSmallBalances, DefaultHideSmallBalances) = '1';
end;

procedure TCoreApp.SetHideSmallBalances(AValue: Boolean);
begin
  FStore.SetSetting(SettingHideSmallBalances, BoolToStr(AValue, '1', '0'));
end;

{ Фильтры по портфелю }

function TCoreApp.FilterPurchases(APortfolioID: Int64; const ASrc: TPurchases): TPurchases;
var
  I: Integer;
begin
  Result := nil;
  if APortfolioID = 0 then
  begin
    Result := ASrc;
    Exit;
  end;
  for I := 0 to High(ASrc) do
    if ASrc[I].PortfolioID = APortfolioID then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := ASrc[I];
    end;
end;

function TCoreApp.FilterSales(APortfolioID: Int64; const ASrc: TSales): TSales;
var
  I: Integer;
begin
  Result := nil;
  if APortfolioID = 0 then
  begin
    Result := ASrc;
    Exit;
  end;
  for I := 0 to High(ASrc) do
    if ASrc[I].PortfolioID = APortfolioID then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := ASrc[I];
    end;
end;

{ Позиции }

function TCoreApp.GetPositions(const APortfolioID: Int64; const ABaseCurID: string): TPositionRows;
var
  Purchases, FP: TPurchases;
  Sales, FS: TSales;
  Usages: TLotUsages;
  Portfolios: TPortfolios;
  Coins: TCoinRefs;
  Quotes: TQuotes;
begin
  Purchases := FStore.ListPurchases;
  Sales := FStore.ListSales;
  Usages := FStore.ListAllUsages;
  Portfolios := FStore.ListPortfolios;
  Coins := FStore.ListCoins;
  Quotes := FStore.ListQuotes;
  FP := FilterPurchases(APortfolioID, Purchases);
  FS := FilterSales(APortfolioID, Sales);
  BuildPositions(FP, FS, Usages, Portfolios, Coins, Quotes, ABaseCurID, Result);
end;

{ Валидация }

procedure TCoreApp.ValidateRefs(const ACoinID, ACurID, ABaseCurID: string;
  APortfolioID: Int64);
var
  C: TCoinRef;
  Port: TPortfolio;
  Curs: TCurRefs;
  CurFound, BaseFound: Boolean;
  I: Integer;
begin
  if not FStore.GetPortfolio(APortfolioID, Port) then
    raise EAppError.Create(rsPortfolioNotFound);
  if not FStore.FindCoin(ACoinID, C) then
    raise EAppError.Create(rsCoinNotInRef);
  Curs := FStore.ListCurrencies;
  CurFound := False;
  BaseFound := False;
  for I := 0 to High(Curs) do
  begin
    if Curs[I].ID = ACurID then
      CurFound := True;
    if Curs[I].ID = ABaseCurID then
      BaseFound := True;
  end;
  if not CurFound then
    raise EAppError.Create(rsCurUnknown);
  if not BaseFound then
    raise EAppError.Create(rsCurUnknown);
  if ABaseCurID <> DefaultBaseCur then
    raise EAppError.Create(rsBaseCurFixed);
end;

procedure TCoreApp.ValidatePurchase(const P: TPurchase; AIsEdit: Boolean);
var
  Used: Int64;
begin
  ValidateRefs(P.CoinID, P.CurID, P.BaseCurID, P.PortfolioID);
  if not ValidOccurredOn(P.OccurredOn) then
    raise EAppError.Create(rsBadDateTime);
  if P.Qty <= 0 then
    raise EAppError.Create(rsQtyMustBePositive);
  if P.Price < 0 then
    raise EAppError.Create(rsPriceNotNegative);
  if P.Rate <= 0 then
    raise EAppError.Create(rsRateMustBePositive);
  if (P.CurID = P.BaseCurID) and (P.Rate <> OneRate) then
    raise EAppError.Create(rsBaseCurRateOne);
  if P.Fee < 0 then
    raise EAppError.Create(rsFeeNotNegative);
  if AIsEdit then
  begin
    Used := FStore.PurchaseUsedQty(P.ID, -1);
    if Used > 0 then
      raise EAppError.Create(rsLotUsedEdit);
  end;
end;

procedure TCoreApp.ValidateSale(const S: TSale; const APicks: TLotPicks);
var
  I: Integer;
  P: TPurchase;
  SumQty, Used: Int64;
  Seen: array of Int64;
  J: Integer;
begin
  ValidateRefs(S.CoinID, S.CurID, S.BaseCurID, S.PortfolioID);
  if not ValidOccurredOn(S.OccurredOn) then
    raise EAppError.Create(rsSaleDateRequired);
  if S.Qty <= 0 then
    raise EAppError.Create(rsSaleQtyMustBePositive);
  if S.Price < 0 then
    raise EAppError.Create(rsSalePriceNotNegative);
  if S.Rate <= 0 then
    raise EAppError.Create(rsSaleRateMustBePositive);
  if (S.CurID = S.BaseCurID) and (S.Rate <> OneRate) then
    raise EAppError.Create(rsBaseCurRateOne);
  if S.Fee < 0 then
    raise EAppError.Create(rsSaleFeeNotNegative);
  if Length(APicks) = 0 then
    raise EAppError.Create(rsNoLotsSelected);

  SumQty := 0;
  Seen := nil;
  for I := 0 to High(APicks) do
  begin
    if APicks[I].Qty <= 0 then
      raise EAppError.Create(rsDeductMustBePositive);
    for J := 0 to High(Seen) do
      if Seen[J] = APicks[I].PurchaseID then
        raise EAppError.Create(rsDeductDuplicate);
    SetLength(Seen, Length(Seen) + 1);
    Seen[High(Seen)] := APicks[I].PurchaseID;

    Inc(SumQty, APicks[I].Qty);
    if not FStore.GetPurchase(APicks[I].PurchaseID, P) then
      raise EAppError.CreateFmt(rsLotNotFound, [APicks[I].PurchaseID]);
    if P.CoinID <> S.CoinID then
      raise EAppError.Create(rsLotWrongCoin);
    if P.BaseCurID <> S.BaseCurID then
      raise EAppError.Create(rsLotWrongBase);
    if P.PortfolioID <> S.PortfolioID then
      raise EAppError.Create(rsLotWrongPortfolio);
    if P.OccurredOn > S.OccurredOn then
      raise EAppError.Create(rsLotAfterSale);
    Used := FStore.PurchaseUsedQty(APicks[I].PurchaseID, S.ID);
    if Used + APicks[I].Qty > P.Qty then
      raise EAppError.Create(rsDeductExceeds);
  end;
  if SumQty <> S.Qty then
    raise EAppError.Create(rsDeductSumMismatch);
end;

{ Операции }

procedure TCoreApp.SaveBuy(const P: TPurchase; out AID: Int64);
var
  IsEdit: Boolean;
  Old: TPurchase;
begin
  IsEdit := (P.ID <> 0) and FStore.GetPurchase(P.ID, Old);
  ValidatePurchase(P, IsEdit);
  if IsEdit then
  begin
    FStore.UpdatePurchase(P);
    AID := P.ID;
  end
  else
    AID := FStore.InsertPurchase(P);
end;

procedure TCoreApp.SaveSell(const S: TSale; const APicks: TLotPicks; out AID: Int64);
var
  Usages: TLotUsages;
  I: Integer;
begin
  ValidateSale(S, APicks);
  SetLength(Usages, Length(APicks));
  for I := 0 to High(APicks) do
  begin
    Usages[I].SaleID := S.ID;
    Usages[I].PurchaseID := APicks[I].PurchaseID;
    Usages[I].Qty := APicks[I].Qty;
  end;
  AID := FStore.SaveSale(S, Usages);
end;

procedure TCoreApp.DeleteOp(AKind: TOpKind; AID: Int64);
var
  Used: Int64;
begin
  if AKind = okBuy then
  begin
    Used := FStore.PurchaseUsedQty(AID, -1);
    if Used > 0 then
      raise EAppError.Create(rsLotUsedDelete);
    FStore.DeletePurchase(AID);
  end
  else
    FStore.DeleteSale(AID);
end;

function TCoreApp.GetPurchase(AID: Int64; out P: TPurchase): Boolean;
begin
  Result := FStore.GetPurchase(AID, P);
end;

function TCoreApp.GetSale(AID: Int64; out S: TSale; out APicks: TLotPicks): Boolean;
var
  U: TLotUsages;
  I: Integer;
begin
  Result := FStore.GetSale(AID, S);
  if not Result then
    Exit;
  U := FStore.ListUsages(AID);
  SetLength(APicks, Length(U));
  for I := 0 to High(U) do
  begin
    APicks[I].PurchaseID := U[I].PurchaseID;
    APicks[I].Qty := U[I].Qty;
  end;
end;

{ Партии для списания }

function TCoreApp.GetLotOptions(const APortfolioID: Int64; const ACoinID, ABaseCurID: string;
  AOnOrBefore: string; AExcludeSaleID: Int64): TLotOptions;
var
  Purchases: TPurchases;
  I, J: Integer;
  P: TPurchase;
  Avail: Int64;
  Opt, Tmp: TLotOption;
begin
  Result := nil;
  if APortfolioID = 0 then
    Exit;
  Purchases := FStore.ListPurchases;
  for I := 0 to High(Purchases) do
  begin
    P := Purchases[I];
    if (P.CoinID <> ACoinID) or (P.BaseCurID <> ABaseCurID) then
      Continue;
    if P.PortfolioID <> APortfolioID then
      Continue;
    if P.OccurredOn > AOnOrBefore then
      Continue;
    Avail := P.Qty - FStore.PurchaseUsedQty(P.ID, AExcludeSaleID);
    if Avail <= 0 then
      Continue;
    Opt.PurchaseID := P.ID;
    Opt.OccurredOn := P.OccurredOn;
    Opt.Note := P.Note;
    Opt.TotalQty := P.Qty;
    Opt.AvailableQty := Avail;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)] := Opt;
  end;
  { FIFO — только начальный порядок предложения распределения. }
  for I := 1 to High(Result) do
  begin
    Tmp := Result[I];
    J := I - 1;
    while (J >= 0) and ((Result[J].OccurredOn > Tmp.OccurredOn)
      or ((Result[J].OccurredOn = Tmp.OccurredOn)
      and (Result[J].PurchaseID > Tmp.PurchaseID))) do
    begin
      Result[J + 1] := Result[J];
      Dec(J);
    end;
    Result[J + 1] := Tmp;
  end;
end;

{ Котировки и курсы }

function TCoreApp.GetQuote(const ACoinID, ACurID: string; out APrice: Int64): Boolean;
var
  Q: TQuote;
begin
  Result := FStore.GetQuote(ACoinID, ACurID, Q);
  if Result then
    APrice := Q.Price;
end;

procedure TCoreApp.SetQuote(const ACoinID, ACurID: string; APrice: Int64);
var
  Q: TQuote;
begin
  Q.CoinID := ACoinID;
  Q.CurID := ACurID;
  Q.Price := APrice;
  Q.FetchedAt := UtcNowIso;
  FStore.SaveQuote(Q);
end;

function TCoreApp.GetFxRate(const ACurID, ABaseCurID: string; out ARate: Int64): Boolean;
var
  R: TFxRate;
begin
  if ACurID = ABaseCurID then
  begin
    ARate := OneRate;
    Exit(True);
  end;
  Result := FStore.GetFxRate(ACurID, ABaseCurID, R);
  if Result then
    ARate := R.Rate;
end;

procedure TCoreApp.SetFxRate(const ACurID, ABaseCurID: string; ARate: Int64);
var
  R: TFxRate;
begin
  R.CurID := ACurID;
  R.BaseCurID := ABaseCurID;
  R.Rate := ARate;
  R.FetchedAt := UtcNowIso;
  FStore.SaveFxRate(R);
end;

function TCoreApp.GetLastFxFetchedAt: string;
begin
  Result := FStore.GetLastFxFetchedAt;
end;

function TCoreApp.ImportCoins(const ALoaded: TCoinRefs): Integer;
var
  Picked: TCoinRefs;
begin
  { Пустой каталог отсекается в CoinGeckoFetchCoins до вызова ImportCoins
    (spec/4-integrations.md §4.2.1). }
  Picked := PickCatalogCoins(ALoaded, FStore.ListUsedCoins);
  FStore.ImportCoins(Picked);
  Result := Length(Picked);
end;

{ Импорт CSV: шаги 7–8 раздела 5 ТЗ. }

type
  TImportLot = record
    PurchaseID: Int64;
    CoinID: string;
    OccurredOn: string;
    AvailableQty: Int64;
  end;
  TImportLots = array of TImportLot;

procedure DeleteFailedFile(const APath: string);
var
  P: string;
begin
  P := CsvFailedPath(APath);
  if FileExists(P) then
    DeleteFile(P);
end;

procedure SortImportLots(var ALots: TImportLots);
var
  I, J: Integer;
  Tmp: TImportLot;
begin
  for I := 1 to High(ALots) do
  begin
    Tmp := ALots[I];
    J := I - 1;
    while (J >= 0) and ((ALots[J].OccurredOn > Tmp.OccurredOn)
      or ((ALots[J].OccurredOn = Tmp.OccurredOn)
      and (ALots[J].PurchaseID > Tmp.PurchaseID))) do
    begin
      ALots[J + 1] := ALots[J];
      Dec(J);
    end;
    ALots[J + 1] := Tmp;
  end;
end;

procedure InsertImportLot(var ALots: TImportLots; const ALot: TImportLot);
var
  I: Integer;
begin
  I := Length(ALots);
  SetLength(ALots, I + 1);
  while (I > 0) and ((ALots[I - 1].OccurredOn > ALot.OccurredOn)
    or ((ALots[I - 1].OccurredOn = ALot.OccurredOn)
    and (ALots[I - 1].PurchaseID > ALot.PurchaseID))) do
  begin
    ALots[I] := ALots[I - 1];
    Dec(I);
  end;
  ALots[I] := ALot;
end;

procedure LoadImportLots(const APurchases: TPurchases;
  const AUsages: TLotUsages; APortfolioID: Int64; out ALots: TImportLots);
var
  I, J: Integer;
  P: TPurchase;
  Used: Int64;
  Lot: TImportLot;
begin
  ALots := nil;
  for I := 0 to High(APurchases) do
  begin
    P := APurchases[I];
    if (P.PortfolioID <> APortfolioID) or (P.BaseCurID <> DefaultBaseCur) then
      Continue;
    Used := 0;
    for J := 0 to High(AUsages) do
      if AUsages[J].PurchaseID = P.ID then
        Inc(Used, AUsages[J].Qty);
    if P.Qty - Used <= 0 then
      Continue;
    Lot.PurchaseID := P.ID;
    Lot.CoinID := P.CoinID;
    Lot.OccurredOn := P.OccurredOn;
    Lot.AvailableQty := P.Qty - Used;
    SetLength(ALots, Length(ALots) + 1);
    ALots[High(ALots)] := Lot;
  end;
  SortImportLots(ALots);
end;

function CsvRowBefore(const A, B: TCsvParsedRow): Boolean;
begin
  if A.OccurredOn <> B.OccurredOn then
    Result := A.OccurredOn < B.OccurredOn
  else if A.Kind <> B.Kind then
    Result := Ord(A.Kind) < Ord(B.Kind)
  else
    Result := A.FileIndex < B.FileIndex;
end;

procedure SortCsvRowsForImport(var ARows: TCsvParsedRows);
var
  I, J: Integer;
  Tmp: TCsvParsedRow;
begin
  for I := 1 to High(ARows) do
  begin
    Tmp := ARows[I];
    J := I - 1;
    while (J >= 0) and CsvRowBefore(Tmp, ARows[J]) do
    begin
      ARows[J + 1] := ARows[J];
      Dec(J);
    end;
    ARows[J + 1] := Tmp;
  end;
end;

procedure SortCsvIssues(var AIssues: TCsvImportIssues);
var
  I, J: Integer;
  Tmp: TCsvImportIssue;
begin
  for I := 1 to High(AIssues) do
  begin
    Tmp := AIssues[I];
    J := I - 1;
    while (J >= 0) and (Tmp.LineNo < AIssues[J].LineNo) do
    begin
      AIssues[J + 1] := AIssues[J];
      Dec(J);
    end;
    AIssues[J + 1] := Tmp;
  end;
end;

procedure TCoreApp.ImportCsv(const APath: string; APortfolioID: Int64;
  out AResult: TCsvImportResult);
var
  ParseRes: TCsvParseResult;
  Port: TPortfolio;
  Coins: TCoinRefs;
  Rows: TCsvParsedRows;
  Issues: TCsvImportIssues;
  I, J, PurchaseCount, SaleCount: Integer;
  Row: TCsvParsedRow;
  P: TPurchase;
  S: TSale;
  Picks: TLotPicks;
  PickLotIdx: array of Integer;
  Usages: TLotUsages;
  Lots: TImportLots;
  AllPurchases: TPurchases;
  AllUsages: TLotUsages;
  Lot: TImportLot;
  Remaining, Take, Shortage: Int64;
  Text: string;

  procedure SetDbError(const AMsg: string);
  begin
    AResult := Default(TCsvImportResult);
    AResult.Outcome := cioDbError;
    AResult.Message := AMsg;
    DeleteFailedFile(APath);
  end;

begin
  AResult := Default(TCsvImportResult);
  if APortfolioID = 0 then
  begin
    AResult.Outcome := cioNotStarted;
    AResult.Message := rsCsvPortfolioRequired;
    Exit;
  end;

  Coins := nil;
  try
    if not FStore.GetPortfolio(APortfolioID, Port) then
    begin
      AResult.Outcome := cioNotStarted;
      AResult.Message := rsPortfolioNotFound;
      Exit;
    end;
    Coins := FStore.ListCoins;
  except
    on E: Exception do
    begin
      SetDbError(E.Message);
      Exit;
    end;
  end;

  ParseRes := ParseCsvImportFile(APath, Coins);
  if ParseRes.Status = cpsFileRefused then
  begin
    AResult.Outcome := cioFileRefused;
    AResult.RefusalCode := ParseRes.RefusalCode;
    AResult.Message := ParseRes.RefusalText;
    DeleteFailedFile(APath);
    Exit;
  end;

  Rows := Copy(ParseRes.Rows, 0, Length(ParseRes.Rows));
  SortCsvRowsForImport(Rows);
  Issues := Copy(ParseRes.Issues, 0, Length(ParseRes.Issues));
  PurchaseCount := 0;
  SaleCount := 0;
  Picks := nil;
  PickLotIdx := nil;
  Usages := nil;
  Lots := nil;
  AllPurchases := nil;
  AllUsages := nil;

  try
    FStore.BeginBatch;
    { X1: один раз загружаем партии портфеля и списания; FIFO ведётся в памяти. }
    AllPurchases := FStore.ListPurchases;
    AllUsages := FStore.ListAllUsages;
    LoadImportLots(AllPurchases, AllUsages, APortfolioID, Lots);

    for I := 0 to High(Rows) do
    begin
      Row := Rows[I];
      if Row.Kind = okBuy then
      begin
        P := Default(TPurchase);
        P.PortfolioID := APortfolioID;
        P.CoinID := Row.CoinID;
        P.OccurredOn := Row.OccurredOn;
        P.CurID := Row.CurID;
        P.BaseCurID := Row.BaseCurID;
        P.Rate := Row.Rate;
        P.Qty := Row.Qty;
        P.Price := Row.Price;
        P.Fee := Row.Fee;
        P.Note := '';
        try
          ValidatePurchase(P, False);
        except
          on E: EAppError do
          begin
            AddCsvIssue(Issues, Row.LineNo, Row.FieldCount, Row.RawLine,
              'B1', E.Message);
            Continue;
          end;
        end;
        P.ID := FStore.InsertPurchase(P);
        Inc(PurchaseCount);
        Lot.PurchaseID := P.ID;
        Lot.CoinID := P.CoinID;
        Lot.OccurredOn := P.OccurredOn;
        Lot.AvailableQty := P.Qty;
        InsertImportLot(Lots, Lot);
      end
      else
      begin
        { X1: FIFO по допустимым партиям; X2/X3: нехватка остатка. }
        Remaining := Row.Qty;
        Picks := nil;
        PickLotIdx := nil;
        for J := 0 to High(Lots) do
        begin
          if Remaining <= 0 then
            Break;
          if (Lots[J].CoinID <> Row.CoinID) or (Lots[J].AvailableQty <= 0) then
            Continue;
          if Lots[J].OccurredOn > Row.OccurredOn then
            Continue;
          if Lots[J].AvailableQty < Remaining then
            Take := Lots[J].AvailableQty
          else
            Take := Remaining;
          SetLength(Picks, Length(Picks) + 1);
          Picks[High(Picks)].PurchaseID := Lots[J].PurchaseID;
          Picks[High(Picks)].Qty := Take;
          SetLength(PickLotIdx, Length(PickLotIdx) + 1);
          PickLotIdx[High(PickLotIdx)] := J;
          Dec(Remaining, Take);
        end;
        if Remaining > 0 then
        begin
          Shortage := Remaining;
          Text := Format(rsCsvInsufficientBalance, [ScaledQtyText(Shortage)]);
          AddCsvIssue(Issues, Row.LineNo, Row.FieldCount, Row.RawLine,
            'X2', Text);
          Continue;
        end;

        S := Default(TSale);
        S.PortfolioID := APortfolioID;
        S.CoinID := Row.CoinID;
        S.OccurredOn := Row.OccurredOn;
        S.CurID := Row.CurID;
        S.BaseCurID := Row.BaseCurID;
        S.Rate := Row.Rate;
        S.Qty := Row.Qty;
        S.Price := Row.Price;
        S.Fee := Row.Fee;
        S.Note := '';
        try
          ValidateSale(S, Picks);
        except
          on E: EAppError do
          begin
            AddCsvIssue(Issues, Row.LineNo, Row.FieldCount, Row.RawLine,
              'B1', E.Message);
            Continue;
          end;
        end;
        SetLength(Usages, Length(Picks));
        for J := 0 to High(Picks) do
        begin
          Usages[J].SaleID := 0;
          Usages[J].PurchaseID := Picks[J].PurchaseID;
          Usages[J].Qty := Picks[J].Qty;
        end;
        FStore.SaveSale(S, Usages);
        for J := 0 to High(Picks) do
          Dec(Lots[PickLotIdx[J]].AvailableQty, Picks[J].Qty);
        Inc(SaleCount);
      end;
    end;
    FStore.CommitBatch;
  except
    on E: Exception do
    begin
      try
        FStore.RollbackBatch;
      except
        { исходная ошибка важнее }
      end;
      SetDbError(E.Message);
      Exit;
    end;
  end;

  SortCsvIssues(Issues);
  AResult.Outcome := cioDone;
  AResult.Purchases := PurchaseCount;
  AResult.Sales := SaleCount;
  AResult.Issues := Issues;
  AResult.FailedPath := CsvFailedPath(APath);
  DeleteFailedFile(APath);
  try
    WriteCsvFailedFile(APath, ParseRes.HeaderLine, ParseRes.HeaderColCount,
      AResult.Issues, AResult.FailedPath);
  except
    on E: Exception do
    begin
      AResult.FailedPath := '';
      AResult.FailedWriteError := E.Message;
      DeleteFailedFile(APath);
    end;
  end;
end;

end.
