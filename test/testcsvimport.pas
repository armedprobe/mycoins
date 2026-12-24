unit TestCsvImport;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, Classes, DateUtils, db, sqldb, sqlite3conn,
  CoreTypes, CoreApp, CoreCsvImport;

type
  TTestCsvImport = class(TTestCase)
  private
    FApp: TCoreApp;
    FDbPath: string;
    FDataDir: string;
    procedure ImportTestCoins;
    function DataFile(const AName: string): string;
    procedure CleanupFailed(const AName: string);
    procedure RunImport(const AName: string; out ARes: TCsvImportResult);
    procedure CheckFileRefused(const AName, ACode, ATextPart: string);
    procedure ExecSqlOnDb(const ASQL: string);
    function QueryIntOnDb(const ASQL: string): Int64;
    function TempPath(const AName: string): string;
    procedure WriteUtf8File(const APath, AContent: string);
    procedure CleanupTemp(const APath: string);
    function FindPosition(const ACoinID: string): TPositionRow;
    function CoinsSignature: string;
    function CursSignature: string;
    function ReadFileText(const APath: string): string;
    procedure SplitCrLf(const AText: string; AList: TStrings);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestOkBasic;
    procedure TestOkBomCrlf;
    procedure TestOkTimeFormats;
    procedure TestOkFee;
    procedure TestOkSellSign;
    procedure TestOkUnsorted;
    procedure TestOkSameTime;
    procedure TestOkExtraColumns;
    procedure TestErrRows;
    procedure TestErrFifo;
    procedure TestX3AndB1;
    procedure TestFailEncoding;
    procedure TestFailDelimiter;
    procedure TestFailNoHeader;
    procedure TestFailNoRows;
    procedure TestFailNoColumn;
    procedure TestFailUnsupported;
    procedure TestFailFeeCurrency;
    procedure TestFailDuplicate;
    procedure TestFailedFileEmptyErrors;
    procedure TestFailedFileReimport;
    procedure TestDbRollback;
    procedure TestNotStartedWithoutPortfolio;
    procedure TestDbErrorCoinsRead;
    procedure TestForeignHeaderF5;
    procedure TestH2AlmostHeaderF5;
    procedure TestOldFailedRemovedOnRefusal;
    procedure TestOldFailedRemovedOnDbError;
    procedure TestReadErrorNoCode;
    procedure TestX1UsesSavedUsages;
    procedure TestX1IgnoresLaterLot;
    procedure TestQuoteEscapingFailedFile;
    procedure TestEmptyLinesNotCopied;
    procedure TestFailedWriteError;
    procedure TestFeeTooManyDecimalsV9;
    procedure TestUnclosedQuoteF2;
    procedure TestQuoteOutsideFieldF2;
    procedure TestLargeImportPerformance;
  end;

implementation

const
  MsgCatalogLoad: string = 'справочник тестовых монет: ';
  MsgRefusedSuffix: string = ': отказ файла';
  MsgRefusalCodeSuffix: string = ': код отказа';
  MsgRefusalTextPrefix: string = ': текст отказа содержит «';
  MsgRefusalTextMid: string = '»: ';
  MsgNoPositionsSuffix: string = ': позиций нет';
  MsgNoFailedFileSuffix: string = ': файл ошибок не создан';
  MsgCoinsCountSuffix: string = ': число монет не изменилось';
  MsgCursCountSuffix: string = ': число валют не изменилось';
  MsgCoinRefSuffix: string = ': coinref не изменился';
  MsgCurRefSuffix: string = ': curref не изменился';
  MsgPositionNotFound: string = 'Позиция не найдена: ';
  MsgIssueLineNo: string = 'номер строки ошибки ';
  MsgIssueLineCode: string = 'код ошибки строки ';
  CsvErrorColumnSuffix: string = ',Ошибка';
  MsgB1Prefix: string = 'текст B1: ';
  MsgDbCausePrefix: string = 'причина ошибки БД: ';
  MsgHasCausePrefix: string = 'есть причина: ';
  MsgMissingDateListPrefix: string = 'перечень полей содержит Дату: ';
  MsgMissingDatePrefix: string = 'недостающее поле Дата: ';
  MsgReadErrorPrefix: string = 'текст ошибки чтения: ';
  MsgUnclosedQuotePrefix: string = 'незакрытая кавычка: ';
  MsgQuoteOutsidePrefix: string = 'кавычка вне поля: ';

function FindDataDir: string;
var
  ExeDir: string;
  Candidates: array[0..3] of string;
  I: Integer;
begin
  ExeDir := ExtractFileDir(ParamStr(0));
  Candidates[0] := 'test' + PathDelim + 'data' + PathDelim + 'csvimport';
  Candidates[1] := ExeDir + PathDelim + '..' + PathDelim + 'test' + PathDelim +
    'data' + PathDelim + 'csvimport';
  Candidates[2] := ExeDir + PathDelim + '..' + PathDelim + '..' + PathDelim +
    'test' + PathDelim + 'data' + PathDelim + 'csvimport';
  Candidates[3] := 'test/data/csvimport';
  for I := 0 to High(Candidates) do
    if DirectoryExists(Candidates[I]) then
      Exit(ExpandFileName(Candidates[I]));
  raise Exception.Create('Не найдена папка test/data/csvimport');
end;

procedure TTestCsvImport.ImportTestCoins;
var
  Coins: TCoinRefs;
begin
  SetLength(Coins, 2);
  Coins[0].ID := 'bitcoin';
  Coins[0].Symbol := 'btc';
  Coins[0].Name := 'Bitcoin';
  Coins[0].IconURL := '';
  Coins[0].MarketCap := 1000000000000;
  Coins[1].ID := 'ethereum';
  Coins[1].Symbol := 'eth';
  Coins[1].Name := 'Ethereum';
  Coins[1].IconURL := '';
  Coins[1].MarketCap := 500000000000;
  AssertEquals(MsgCatalogLoad, 2, FApp.ImportCoins(Coins));
end;

procedure TTestCsvImport.SetUp;
begin
  FDataDir := FindDataDir;
  FDbPath := IncludeTrailingPathDelimiter(GetTempDir) + 'mycoins_csvtest_' +
    IntToStr(Random(1000000000)) + '.db';
  if FileExists(FDbPath) then
    DeleteFile(FDbPath);
  FApp := TCoreApp.Create;
  FApp.Open(FDbPath);
  ImportTestCoins;
end;

procedure TTestCsvImport.TearDown;
const
  Names: array[0..17] of string = (
    'ok_basic', 'ok_bom_crlf', 'ok_time_formats', 'ok_fee', 'ok_sell_sign',
    'ok_unsorted', 'ok_same_time', 'ok_extra_columns', 'err_rows', 'err_fifo',
    'fail_encoding', 'fail_delimiter', 'fail_no_header', 'fail_no_rows',
    'fail_no_column', 'fail_unsupported', 'fail_fee_currency', 'fail_duplicate');
var
  I: Integer;
begin
  FApp.Close;
  FApp.Free;
  if FileExists(FDbPath) then
    DeleteFile(FDbPath);
  for I := 0 to High(Names) do
    CleanupFailed(Names[I]);
end;

function TTestCsvImport.DataFile(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(FDataDir) + AName;
end;

procedure TTestCsvImport.CleanupFailed(const AName: string);
var
  P: string;
begin
  P := CsvFailedPath(DataFile(AName));
  if FileExists(P) then
    DeleteFile(P);
end;

procedure TTestCsvImport.RunImport(const AName: string;
  out ARes: TCsvImportResult);
begin
  CleanupFailed(AName);
  FApp.ImportCsv(DataFile(AName), FApp.DefaultPortfolioID, ARes);
end;

procedure TTestCsvImport.CheckFileRefused(const AName, ACode, ATextPart: string);
var
  Res: TCsvImportResult;
  CoinsBefore, CoinsAfter, Coins: TCoinRefs;
  CursBefore, CursAfter: TCurRefs;
  I: Integer;
  FailedPath: string;
begin
  Coins := FApp.ListCoins;
  SetLength(CoinsBefore, Length(Coins));
  for I := 0 to High(Coins) do
    CoinsBefore[I] := Coins[I];
  CursBefore := FApp.ListCurrencies;

  CleanupFailed(AName);
  FailedPath := CsvFailedPath(DataFile(AName));
  FApp.ImportCsv(DataFile(AName), FApp.DefaultPortfolioID, Res);

  AssertTrue(AName + MsgRefusedSuffix, Res.Outcome = cioFileRefused);
  AssertEquals(AName + MsgRefusalCodeSuffix, ACode, Res.RefusalCode);
  if ATextPart <> '' then
    AssertTrue(AName + MsgRefusalTextPrefix + ATextPart + MsgRefusalTextMid +
      Res.Message, Pos(ATextPart, Res.Message) > 0);
  AssertEquals(AName + MsgNoPositionsSuffix, 0, Length(FApp.GetPositions(0, DefaultBaseCur)));
  AssertFalse(AName + MsgNoFailedFileSuffix, FileExists(FailedPath));

  CoinsAfter := FApp.ListCoins;
  CursAfter := FApp.ListCurrencies;
  AssertEquals(AName + MsgCoinsCountSuffix, Length(CoinsBefore),
    Length(CoinsAfter));
  AssertEquals(AName + MsgCursCountSuffix, Length(CursBefore),
    Length(CursAfter));
  for I := 0 to High(CoinsBefore) do
    AssertEquals(AName + MsgCoinRefSuffix,
      CoinsBefore[I].ID + '/' + CoinsBefore[I].Symbol,
      CoinsAfter[I].ID + '/' + CoinsAfter[I].Symbol);
  for I := 0 to High(CursBefore) do
    AssertEquals(AName + MsgCurRefSuffix, CursBefore[I].ID,
      CursAfter[I].ID);
end;

procedure TTestCsvImport.ExecSqlOnDb(const ASQL: string);
var
  Conn: TSQLite3Connection;
  Tran: TSQLTransaction;
  Q: TSQLQuery;
begin
  Conn := TSQLite3Connection.Create(nil);
  Tran := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Conn.DatabaseName := FDbPath;
    Conn.Transaction := Tran;
    Tran.DataBase := Conn;
    Q.DataBase := Conn;
    Q.Transaction := Tran;
    Conn.Open;
    Tran.StartTransaction;
    Q.SQL.Text := ASQL;
    Q.ExecSQL;
    Tran.Commit;
    Q.Close;
    Conn.Close;
  finally
    Q.Free;
    Tran.Free;
    Conn.Free;
  end;
end;

function TTestCsvImport.QueryIntOnDb(const ASQL: string): Int64;
var
  Conn: TSQLite3Connection;
  Tran: TSQLTransaction;
  Q: TSQLQuery;
begin
  Conn := TSQLite3Connection.Create(nil);
  Tran := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    Conn.DatabaseName := FDbPath;
    Conn.Transaction := Tran;
    Tran.DataBase := Conn;
    Q.DataBase := Conn;
    Q.Transaction := Tran;
    Conn.Open;
    Tran.StartTransaction;
    Q.SQL.Text := ASQL;
    Q.Open;
    Result := Q.Fields[0].AsLargeInt;
    Q.Close;
    Tran.Commit;
    Conn.Close;
  finally
    Q.Free;
    Tran.Free;
    Conn.Free;
  end;
end;

function TTestCsvImport.TempPath(const AName: string): string;
begin
  Result := IncludeTrailingPathDelimiter(GetTempDir) + 'mycoins_csv_' +
    IntToStr(Random(1000000000)) + '_' + AName;
end;

procedure TTestCsvImport.WriteUtf8File(const APath, AContent: string);
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(APath, fmCreate);
  try
    if AContent <> '' then
      FS.WriteBuffer(AContent[1], Length(AContent));
  finally
    FS.Free;
  end;
end;

procedure TTestCsvImport.CleanupTemp(const APath: string);
var
  P: string;
begin
  if FileExists(APath) then
    DeleteFile(APath);
  P := CsvFailedPath(APath);
  if FileExists(P) then
    DeleteFile(P);
end;

function TTestCsvImport.FindPosition(const ACoinID: string): TPositionRow;
var
  Pos: TPositionRows;
  I: Integer;
begin
  Pos := FApp.GetPositions(0, DefaultBaseCur);
  for I := 0 to High(Pos) do
    if Pos[I].CoinID = ACoinID then
      Exit(Pos[I]);
  Fail(MsgPositionNotFound + ACoinID);
  Result := Default(TPositionRow);
end;

function TTestCsvImport.CoinsSignature: string;
var
  Coins: TCoinRefs;
  I: Integer;
begin
  Coins := FApp.ListCoins;
  Result := '';
  for I := 0 to High(Coins) do
    Result := Result + Coins[I].ID + ':' + Coins[I].Symbol + ';';
end;

function TTestCsvImport.CursSignature: string;
var
  Curs: TCurRefs;
  I: Integer;
begin
  Curs := FApp.ListCurrencies;
  Result := '';
  for I := 0 to High(Curs) do
    Result := Result + Curs[I].ID + ';';
end;

function TTestCsvImport.ReadFileText(const APath: string): string;
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    if FS.Size > 0 then
    begin
      SetLength(Result, FS.Size);
      FS.ReadBuffer(Result[1], FS.Size);
    end
    else
      Result := '';
  finally
    FS.Free;
  end;
end;

procedure TTestCsvImport.SplitCrLf(const AText: string; AList: TStrings);
var
  P: Integer;
  S: string;
begin
  AList.Clear;
  S := AText;
  while S <> '' do
  begin
    P := Pos(#13#10, S);
    if P = 0 then
    begin
      AList.Add(S);
      Break;
    end;
    AList.Add(Copy(S, 1, P - 1));
    Delete(S, 1, P + 1);
  end;
end;

procedure TTestCsvImport.TestOkBasic;
var
  Res: TCsvImportResult;
  CoinsBefore, CursBefore: string;
  Eth, Btc: TPositionRow;
begin
  CoinsBefore := CoinsSignature;
  CursBefore := CursSignature;
  RunImport('ok_basic.csv', Res);
  AssertTrue('импорт завершён', Res.Outcome = cioDone);
  AssertEquals('покупок', 2, Res.Purchases);
  AssertEquals('продаж', 1, Res.Sales);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  AssertEquals('coinref не изменился', CoinsBefore, CoinsSignature);
  AssertEquals('curref не изменился', CursBefore, CursSignature);

  Eth := FindPosition('ethereum');
  AssertEquals('ETH остаток', Int64(125000000), Eth.Qty);
  AssertEquals('ETH себестоимость', 2250.3125, Eth.Cost, 1e-6);
  AssertEquals('ETH операций', 2, Length(Eth.Ops));
  AssertEquals('дата покупки ETH', '2026-11-05 09:15', Eth.Ops[0].OccurredOn);
  AssertEquals('комиссия без колонки = 0', Int64(0), Eth.Ops[0].Fee);
  AssertEquals('дата продажи ETH', '2026-11-07 12:40', Eth.Ops[1].OccurredOn);
  AssertEquals('P&L продажи ETH', 187.8125, Eth.Ops[1].PnL, 1e-6);

  Btc := FindPosition('bitcoin');
  AssertEquals('BTC остаток', Int64(100000000), Btc.Qty);
  AssertEquals('BTC себестоимость', 30000.0, Btc.Cost, 1e-6);
  AssertEquals('дата покупки BTC', '2026-11-06 08:05', Btc.Ops[0].OccurredOn);
end;

procedure TTestCsvImport.TestOkBomCrlf;
var
  Res: TCsvImportResult;
  Btc: TPositionRow;
begin
  RunImport('ok_bom_crlf.csv', Res);
  AssertTrue('импорт BOM/CRLF', Res.Outcome = cioDone);
  AssertEquals('покупок', 1, Res.Purchases);
  AssertEquals('продаж', 1, Res.Sales);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  Btc := FindPosition('bitcoin');
  AssertEquals('BTC остаток', Int64(50000000), Btc.Qty);
  AssertEquals('BTC себестоимость остатка', 13500.0, Btc.Cost, 1e-6);
  AssertEquals('P&L продажи', 375.0, Btc.Ops[1].PnL, 1e-6);
end;

procedure TTestCsvImport.TestOkTimeFormats;
var
  Res: TCsvImportResult;
  Btc: TPositionRow;
begin
  RunImport('ok_time_formats.csv', Res);
  AssertTrue('импорт дат', Res.Outcome = cioDone);
  AssertEquals('покупок', 6, Res.Purchases);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  Btc := FindPosition('bitcoin');
  AssertEquals('операций', 6, Length(Btc.Ops));
  AssertEquals('00:00 #1', '2026-12-15 00:00', Btc.Ops[0].OccurredOn);
  AssertEquals('00:00 #2', '2026-12-15 00:00', Btc.Ops[1].OccurredOn);
  AssertEquals('секунды отброшены 09:05', '2026-12-15 09:05',
    Btc.Ops[2].OccurredOn);
  AssertEquals('10:10', '2026-12-15 10:10', Btc.Ops[3].OccurredOn);
  AssertEquals('11:36', '2026-12-15 11:36', Btc.Ops[4].OccurredOn);
  AssertEquals('секунды отброшены 23:59', '2026-12-15 23:59',
    Btc.Ops[5].OccurredOn);
end;

procedure TTestCsvImport.TestOkFee;
var
  Res: TCsvImportResult;
  Btc: TPositionRow;
begin
  RunImport('ok_fee.csv', Res);
  AssertTrue('импорт комиссии', Res.Outcome = cioDone);
  AssertEquals('покупок', 3, Res.Purchases);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  Btc := FindPosition('bitcoin');
  AssertEquals('операций', 3, Length(Btc.Ops));
  AssertEquals('комиссия 12.5', Int64(125000), Btc.Ops[0].Fee);
  AssertEquals('пустая комиссия = 0', Int64(0), Btc.Ops[1].Fee);
  AssertEquals('комиссия 0.0001', Int64(1), Btc.Ops[2].Fee);
  AssertEquals('себестоимость с комиссиями', 73012.5001, Btc.Cost, 1e-6);
end;

procedure TTestCsvImport.TestOkSellSign;
var
  Res: TCsvImportResult;
  Btc: TPositionRow;
  SellQty: Int64;
  SellPnl: Double;
  I: Integer;
begin
  RunImport('ok_sell_sign.csv', Res);
  AssertTrue('импорт с минусом продажи', Res.Outcome = cioDone);
  AssertEquals('покупок', 1, Res.Purchases);
  AssertEquals('продаж', 1, Res.Sales);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  Btc := FindPosition('bitcoin');
  AssertEquals('остаток 4.9', Int64(490000000), Btc.Qty);
  SellQty := 0;
  SellPnl := 0;
  for I := 0 to High(Btc.Ops) do
    if Btc.Ops[I].Kind = okSell then
    begin
      SellQty := Btc.Ops[I].Qty;
      SellPnl := Btc.Ops[I].PnL;
    end;
  AssertEquals('количество продажи положительное', Int64(1510000000), SellQty);
  AssertEquals('P&L продажи', 15100.0, SellPnl, 1e-6);
end;

procedure TTestCsvImport.TestOkUnsorted;
var
  Res: TCsvImportResult;
  Btc: TPositionRow;
  I: Integer;
  SalePnl: Double;
begin
  RunImport('ok_unsorted.csv', Res);
  AssertTrue('импорт неупорядоченных строк', Res.Outcome = cioDone);
  AssertEquals('покупок', 2, Res.Purchases);
  AssertEquals('продаж', 1, Res.Sales);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  Btc := FindPosition('bitcoin');
  AssertEquals('остаток 1.5', Int64(150000000), Btc.Qty);
  AssertEquals('себестоимость остатка', 38500.0, Btc.Cost, 1e-6);
  SalePnl := 0;
  for I := 0 to High(Btc.Ops) do
    if Btc.Ops[I].Kind = okSell then
      SalePnl := Btc.Ops[I].PnL;
  AssertEquals('FIFO списал раннюю партию', 1500.0, SalePnl, 1e-6);
end;

procedure TTestCsvImport.TestOkSameTime;
var
  Res: TCsvImportResult;
  Btc: TPositionRow;
begin
  RunImport('ok_same_time.csv', Res);
  AssertTrue('импорт одинакового времени', Res.Outcome = cioDone);
  AssertEquals('покупок', 2, Res.Purchases);
  AssertEquals('продаж', 1, Res.Sales);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  Btc := FindPosition('bitcoin');
  AssertEquals('остаток', Int64(100000000), Btc.Qty);
  AssertEquals('осталась вторая по файлу покупка', 12000.0, Btc.Cost, 1e-6);
  AssertEquals('операций', 3, Length(Btc.Ops));
  AssertTrue('сначала покупка #1', (Btc.Ops[0].Kind = okBuy) and
    (Btc.Ops[0].Price = 1000000000000));
  AssertTrue('затем покупка #2', (Btc.Ops[1].Kind = okBuy) and
    (Btc.Ops[1].Price = 1200000000000));
  AssertTrue('затем продажа', Btc.Ops[2].Kind = okSell);
  AssertEquals('P&L продажи', 10000.0, Btc.Ops[2].PnL, 1e-6);
end;

procedure TTestCsvImport.TestOkExtraColumns;
var
  Res: TCsvImportResult;
  Eth: TPositionRow;
begin
  RunImport('ok_extra_columns.csv', Res);
  AssertTrue('импорт с лишними колонками', Res.Outcome = cioDone);
  AssertEquals('покупок', 1, Res.Purchases);
  AssertEquals('продаж', 1, Res.Sales);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  Eth := FindPosition('ethereum');
  AssertEquals('остаток', Int64(150000000), Eth.Qty);
  AssertEquals('себестоимость остатка', 2250.0, Eth.Cost, 1e-6);
  AssertEquals('P&L продажи', 100.0, Eth.Ops[1].PnL, 1e-6);
end;

procedure TTestCsvImport.TestErrRows;
const
  ExpectedCodes: array[0..17] of string = (
    'V1', 'V1', 'V2', 'V3', 'V3', 'V4', 'V5', 'V6', 'V7', 'V8',
    'V9', 'V9', 'V10', 'V11', 'V11', 'R1', 'R1', 'R2');
var
  Res: TCsvImportResult;
  I: Integer;
  Btc: TPositionRow;
  FailedPath, Body, HeaderExpected: string;
  Lines: TStringList;
begin
  RunImport('err_rows.csv', Res);
  AssertTrue('импорт с ошибками строк', Res.Outcome = cioDone);
  AssertEquals('покупок', 1, Res.Purchases);
  AssertEquals('продаж', 1, Res.Sales);
  AssertEquals('ошибок', 18, Length(Res.Issues));
  for I := 0 to High(ExpectedCodes) do
  begin
    AssertEquals(MsgIssueLineNo + IntToStr(I), I + 3,
      Res.Issues[I].LineNo);
    AssertEquals(MsgIssueLineCode + IntToStr(I + 3),
      ExpectedCodes[I], Res.Issues[I].Code);
  end;
  AssertEquals('R1 нет монеты', 'монеты нет в справочнике',
    Res.Issues[15].Text);
  AssertEquals('R1 второй неизвестный актив', 'монеты нет в справочнике', Res.Issues[16].Text);
  AssertEquals('R2 валюта', 'валюта не поддерживается', Res.Issues[17].Text);
  AssertEquals('V2 пустое поле', 'пустое обязательное поле: Дата',
    Res.Issues[2].Text);

  Btc := FindPosition('bitcoin');
  AssertEquals('остаток BTC', Int64(50000000), Btc.Qty);
  AssertEquals('P&L валидной продажи', 1000.0, Btc.Ops[1].PnL, 1e-6);
  AssertEquals('операций BTC (валидные строки)', 2, Length(Btc.Ops));

  FailedPath := DataFile('err_rows-failed.csv');
  AssertEquals('путь файла ошибок', FailedPath, Res.FailedPath);
  AssertTrue('файл ошибок создан', FileExists(FailedPath));
  AssertEquals('ошибка записи файла ошибок отсутствует', '', Res.FailedWriteError);
  Body := ReadFileText(FailedPath);
  AssertTrue('BOM в начале файла ошибок', (Length(Body) >= 3) and
    (Ord(Body[1]) = $EF) and (Ord(Body[2]) = $BB) and (Ord(Body[3]) = $BF));
  AssertFalse('одинарных LF нет', Pos(#10, StringReplace(Body, #13#10, '',
    [rfReplaceAll])) > 0);
  Body := Copy(Body, 4, MaxInt);
  Lines := TStringList.Create;
  try
    SplitCrLf(Body, Lines);
    AssertEquals('строк в файле ошибок: заголовок + 18', 19, Lines.Count);
    HeaderExpected := ReadFileText(DataFile('err_rows.csv'));
    HeaderExpected := Copy(HeaderExpected, 1, Pos(#10, HeaderExpected) - 1);
    HeaderExpected := StringReplace(HeaderExpected, #13, '', [rfReplaceAll]);
    AssertEquals('заголовок с колонкой Ошибка',
      HeaderExpected + CsvErrorColumnSuffix, Lines[0]);
    AssertTrue('строка с лишними полями как есть',
      Pos('2026-11-01,10:05,Buy,ETH,2.0,2000,USD,,,EXTRA,V1: ',
        Lines[2]) = 1);
    AssertTrue('строка с недостающими полями дополнена',
      Pos('2026-11-01,10:00,Buy,BTC,1.0,30000,USD,,,V1: ',
        Lines[1]) = 1);
    AssertTrue('R1 текст в файле ошибок',
      Pos(',R1: монеты нет в справочнике', Lines[16]) > 0);
    AssertTrue('R1 второй неизвестный актив в файле ошибок',
      Pos(',R1: монеты нет в справочнике', Lines[17]) > 0);
    AssertTrue('R2 в файле ошибок',
      Pos(',R2: валюта не поддерживается', Lines[18]) > 0);
  finally
    Lines.Free;
  end;
end;

procedure TTestCsvImport.TestErrFifo;
var
  Res: TCsvImportResult;
  Btc: TPositionRow;
begin
  RunImport('err_fifo.csv', Res);
  AssertTrue('импорт с нехваткой остатка', Res.Outcome = cioDone);
  AssertEquals('покупок', 1, Res.Purchases);
  AssertEquals('продаж', 0, Res.Sales);
  AssertEquals('ошибок', 2, Length(Res.Issues));
  AssertEquals('строка 3', 3, Res.Issues[0].LineNo);
  AssertEquals('код X2', 'X2', Res.Issues[0].Code);
  AssertEquals('нехватка 0.5', 'недостаточно остатка: не хватает 0.5',
    Res.Issues[0].Text);
  AssertEquals('строка 4', 4, Res.Issues[1].LineNo);
  AssertEquals('код X2', 'X2', Res.Issues[1].Code);
  AssertEquals('нехватка 0.25', 'недостаточно остатка: не хватает 0.25',
    Res.Issues[1].Text);
  Btc := FindPosition('bitcoin');
  AssertEquals('остаток не тронут', Int64(100000000), Btc.Qty);
  AssertEquals('операций только покупка', 1, Length(Btc.Ops));
  AssertTrue('файл ошибок создан', FileExists(DataFile('err_fifo-failed.csv')));
end;

procedure TTestCsvImport.TestX3AndB1;
var
  Res: TCsvImportResult;
  Lines: TStringList;
  Body: string;
begin
  CleanupFailed('err_fifo.csv');
  { Убираем валюту usd из curref: закупка отвергается B1, продажи получают X2. }
  ExecSqlOnDb('DELETE FROM curref WHERE cur_id = ''usd''');
  FApp.ImportCsv(DataFile('err_fifo.csv'), FApp.DefaultPortfolioID, Res);
  AssertTrue('импорт завершён с ошибками строк', Res.Outcome = cioDone);
  AssertEquals('покупок', 0, Res.Purchases);
  AssertEquals('продаж', 0, Res.Sales);
  AssertEquals('ошибок', 3, Length(Res.Issues));
  AssertEquals('строка 2', 2, Res.Issues[0].LineNo);
  AssertEquals('код B1', 'B1', Res.Issues[0].Code);
  AssertTrue(MsgB1Prefix + Res.Issues[0].Text,
    Pos('Неизвестная валюта', Res.Issues[0].Text) > 0);
  AssertEquals('строка 3 X2', 3, Res.Issues[1].LineNo);
  AssertEquals('код X2 после отказа покупки', 'X2', Res.Issues[1].Code);
  AssertEquals('нехватка 1.5', 'недостаточно остатка: не хватает 1.5',
    Res.Issues[1].Text);
  AssertEquals('строка 4 X2', 4, Res.Issues[2].LineNo);
  AssertEquals('код X2', 'X2', Res.Issues[2].Code);
  AssertEquals('нехватка 0.25', 'недостаточно остатка: не хватает 0.25',
    Res.Issues[2].Text);
  AssertEquals('позиций нет', 0, Length(FApp.GetPositions(0, DefaultBaseCur)));
  AssertTrue('файл ошибок создан', FileExists(DataFile('err_fifo-failed.csv')));
  Body := ReadFileText(DataFile('err_fifo-failed.csv'));
  Lines := TStringList.Create;
  try
    SplitCrLf(Copy(Body, 4, MaxInt), Lines);
    AssertTrue('B1 в файле ошибок', Pos(',B1: Неизвестная валюта', Lines[1]) > 0);
  finally
    Lines.Free;
  end;
end;

procedure TTestCsvImport.TestFailEncoding;
begin
  CheckFileRefused('fail_encoding.csv', 'F1', 'UTF-8');
end;

procedure TTestCsvImport.TestFailDelimiter;
begin
  CheckFileRefused('fail_delimiter.csv', 'F2', 'запятой');
end;

procedure TTestCsvImport.TestFailNoHeader;
begin
  CheckFileRefused('fail_no_header.csv', 'F3', 'заголовка');
end;

procedure TTestCsvImport.TestFailNoRows;
begin
  CheckFileRefused('fail_no_rows.csv', 'F3', 'строк');
end;

procedure TTestCsvImport.TestFailNoColumn;
begin
  CheckFileRefused('fail_no_column.csv', 'F5', 'Цена');
end;

procedure TTestCsvImport.TestFailUnsupported;
begin
  CheckFileRefused('fail_unsupported.csv', 'F6', 'Комиссия (BYN)');
end;

procedure TTestCsvImport.TestFailFeeCurrency;
begin
  CheckFileRefused('fail_fee_currency.csv', 'F7', 'USD');
end;

procedure TTestCsvImport.TestFailDuplicate;
begin
  CheckFileRefused('fail_duplicate.csv', 'H3', 'Дата');
end;

procedure TTestCsvImport.TestFailedFileEmptyErrors;
var
  Res: TCsvImportResult;
  Body: string;
  HeaderLine, Expected: string;
begin
  RunImport('ok_basic.csv', Res);
  AssertTrue('импорт завершён', Res.Outcome = cioDone);
  AssertEquals('ошибок нет', 0, Length(Res.Issues));
  AssertTrue('файл ошибок создан', FileExists(DataFile('ok_basic-failed.csv')));
  Body := ReadFileText(DataFile('ok_basic-failed.csv'));
  AssertTrue('BOM файла ошибок', (Length(Body) >= 3) and
    (Ord(Body[1]) = $EF) and (Ord(Body[2]) = $BB) and (Ord(Body[3]) = $BF));
  HeaderLine := ReadFileText(DataFile('ok_basic.csv'));
  HeaderLine := Copy(HeaderLine, 1, Pos(#10, HeaderLine) - 1);
  HeaderLine := StringReplace(HeaderLine, #13, '', [rfReplaceAll]);
  Expected := HeaderLine + CsvErrorColumnSuffix + #13#10;
  AssertEquals('только заголовок с колонкой Ошибка', Expected,
    Copy(Body, 4, MaxInt));
end;

procedure TTestCsvImport.TestFailedFileReimport;
var
  Res, Res2: TCsvImportResult;
  FixedPath, FailedPath: string;
  FS: TFileStream;
  Content: string;
  Btc: TPositionRow;
begin
  RunImport('err_rows.csv', Res);
  AssertTrue('первый импорт завершён', Res.Outcome = cioDone);
  AssertTrue('файл ошибок создан', FileExists(DataFile('err_rows-failed.csv')));

  FixedPath := IncludeTrailingPathDelimiter(GetTempDir) + 'mycoins_fixed_' +
    IntToStr(Random(1000000000)) + '.csv';
  FailedPath := CsvFailedPath(FixedPath);
  Content := 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,Комиссия,' +
    'Сумма (USD),Ошибка' + #13#10 +
    '2026-11-05,10:00,Buy,BTC,2,30000,USD,1.5,60000,R1: старая ошибка' +
    #13#10;
  FS := TFileStream.Create(FixedPath, fmCreate);
  try
    FS.WriteBuffer(Content[1], Length(Content));
  finally
    FS.Free;
  end;
  try
    FApp.ImportCsv(FixedPath, FApp.DefaultPortfolioID, Res2);
    AssertTrue('исправленный файл импортирован', Res2.Outcome = cioDone);
    AssertEquals('покупок', 1, Res2.Purchases);
    AssertEquals('ошибок нет (колонка Ошибка игнорируется)', 0,
      Length(Res2.Issues));
    Btc := FindPosition('bitcoin');
    AssertEquals('остаток 2 + 0.5 из первого импорта', Int64(250000000), Btc.Qty);
    AssertEquals('себестоимость с комиссией', 75001.5, Btc.Cost, 1e-6);
  finally
    if FileExists(FixedPath) then
      DeleteFile(FixedPath);
    if FileExists(FailedPath) then
      DeleteFile(FailedPath);
  end;
end;

procedure TTestCsvImport.TestDbRollback;
var
  Res: TCsvImportResult;
begin
  CleanupFailed('ok_basic.csv');
  { Триггер создаём до открытия рабочего соединения, чтобы не менять схему
    под уже открытым соединением. }
  FApp.Close;
  ExecSqlOnDb('CREATE TRIGGER force_sale_error BEFORE INSERT ON sale ' +
    'BEGIN SELECT RAISE(ABORT, ''forced db error''); END');
  FApp.Open(FDbPath);
  FApp.ImportCsv(DataFile('ok_basic.csv'), FApp.DefaultPortfolioID, Res);
  AssertTrue('ошибка БД', Res.Outcome = cioDbError);
  AssertTrue(MsgDbCausePrefix + Res.Message,
    Pos('forced db error', Res.Message) > 0);
  AssertEquals('счётчик покупок', 0, Res.Purchases);
  AssertEquals('счётчик продаж', 0, Res.Sales);
  AssertEquals('позиций нет (откат)', 0,
    Length(FApp.GetPositions(0, DefaultBaseCur)));
  AssertFalse('файл ошибок не создан', FileExists(DataFile('ok_basic-failed.csv')));
end;

procedure TTestCsvImport.TestNotStartedWithoutPortfolio;
var
  Res: TCsvImportResult;
begin
  CleanupFailed('ok_basic.csv');
  FApp.ImportCsv(DataFile('ok_basic.csv'), 0, Res);
  AssertTrue('без портфеля импорт не запускается', Res.Outcome = cioNotStarted);
  AssertTrue('есть причина', Res.Message <> '');
  AssertEquals('позиций нет', 0, Length(FApp.GetPositions(0, DefaultBaseCur)));
  AssertFalse('файл ошибок не создан',
    FileExists(DataFile('ok_basic-failed.csv')));

  FApp.ImportCsv(DataFile('no_such_file.csv'), 999999, Res);
  AssertTrue('несуществующий портфель', Res.Outcome = cioNotStarted);
  FApp.ImportCsv(DataFile('no_such_file.csv'), 0, Res);
  AssertTrue('файл не читается при невыполненном R3',
    Res.Outcome = cioNotStarted);
end;

procedure TTestCsvImport.TestDbErrorCoinsRead;
var
  Res: TCsvImportResult;
  P: TPurchase;
  BuyID: Int64;
begin
  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'bitcoin';
  P.OccurredOn := '2026-01-01 10:00';
  P.CurID := DefaultBaseCur;
  P.BaseCurID := DefaultBaseCur;
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 10000000000;
  FApp.SaveBuy(P, BuyID);

  FApp.Close;
  ExecSqlOnDb('DROP TABLE coinref');
  ExecSqlOnDb('CREATE TABLE coinref(coin_id TEXT PRIMARY KEY, symbol TEXT, icon_url TEXT)');
  FApp.Open(FDbPath);

  FApp.ImportCsv(DataFile('ok_basic.csv'), FApp.DefaultPortfolioID, Res);
  AssertTrue('сбой чтения справочника даёт cioDbError', Res.Outcome = cioDbError);
  AssertTrue(MsgHasCausePrefix + Res.Message, Res.Message <> '');
  AssertEquals('покупки не изменились', Int64(1),
    QueryIntOnDb('SELECT COUNT(*) FROM purchase'));
  AssertEquals('продажи не появились', Int64(0),
    QueryIntOnDb('SELECT COUNT(*) FROM sale'));
  AssertEquals('списания не появились', Int64(0),
    QueryIntOnDb('SELECT COUNT(*) FROM lotusage'));
end;

procedure TTestCsvImport.TestForeignHeaderF5;
var
  Res: TCsvImportResult;
  Tmp: string;
begin
  Tmp := TempPath('foreign_header.csv');
  WriteUtf8File(Tmp, 'Чужая колонка 1,Чужая колонка 2' + #13#10 +
    '1,2' + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('отказ файла', Res.Outcome = cioFileRefused);
    AssertEquals('код F5, не F3', 'F5', Res.RefusalCode);
    AssertTrue(MsgMissingDateListPrefix + Res.Message,
      Pos('Дата', Res.Message) > 0);
    AssertFalse('файл ошибок не создан',
      FileExists(CsvFailedPath(Tmp)));
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestH2AlmostHeaderF5;
var
  Res: TCsvImportResult;
  Tmp: string;
begin
  Tmp := TempPath('almost_header.csv');
  WriteUtf8File(Tmp, 'Дата и времена,Время,Тип,Актив,Количество,Цена,' +
    'Валюта цены,Сумма (USD)' + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('отказ файла', Res.Outcome = cioFileRefused);
    AssertEquals('почти совпадающий заголовок даёт F5', 'F5',
      Res.RefusalCode);
    AssertTrue(MsgMissingDatePrefix + Res.Message,
      Pos('Дата', Res.Message) > 0);
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestOldFailedRemovedOnRefusal;
var
  Res: TCsvImportResult;
  Tmp, Failed: string;
begin
  Tmp := TempPath('old_refusal.csv');
  Failed := CsvFailedPath(Tmp);
  WriteUtf8File(Tmp, 'Чужая колонка 1,Чужая колонка 2' + #13#10);
  WriteUtf8File(Failed, 'старый файл ошибок');
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('отказ файла', Res.Outcome = cioFileRefused);
    AssertFalse('прежний файл ошибок удалён при отказе',
      FileExists(Failed));
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestOldFailedRemovedOnDbError;
var
  Res: TCsvImportResult;
  Tmp, Failed: string;
begin
  Tmp := TempPath('old_dberror.csv');
  Failed := CsvFailedPath(Tmp);
  WriteUtf8File(Tmp, 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Сумма (USD)' + #13#10 +
    '2026-01-01,10:00,Buy,BTC,1,100,USD,100' + #13#10);
  WriteUtf8File(Failed, 'старый файл ошибок');
  FApp.Close;
  ExecSqlOnDb('CREATE TRIGGER force_buy_error BEFORE INSERT ON purchase ' +
    'BEGIN SELECT RAISE(ABORT, ''forced db error''); END');
  FApp.Open(FDbPath);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('ошибка БД', Res.Outcome = cioDbError);
    AssertFalse('прежний файл ошибок удалён при ошибке БД',
      FileExists(Failed));
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestReadErrorNoCode;
var
  Res: TCsvImportResult;
  TmpDir: string;
begin
  TmpDir := TempPath('read_error_dir');
  CreateDir(TmpDir);
  try
    FApp.ImportCsv(TmpDir, FApp.DefaultPortfolioID, Res);
    AssertTrue('ошибка чтения — отказ файла',
      (Res.Outcome = cioFileRefused) or (Res.Outcome = cioDbError));
    if Res.Outcome = cioFileRefused then
    begin
      AssertEquals('код ошибки чтения пуст', '', Res.RefusalCode);
      AssertTrue(MsgReadErrorPrefix + Res.Message,
        Pos('не удалось прочитать', Res.Message) > 0);
    end
    else
      AssertTrue('причина есть', Res.Message <> '');
  finally
    if DirectoryExists(TmpDir) then
      RemoveDir(TmpDir);
  end;
end;

procedure TTestCsvImport.TestX1UsesSavedUsages;
var
  Res: TCsvImportResult;
  P: TPurchase;
  S: TSale;
  Picks: TLotPicks;
  BuyID, SellID: Int64;
  Tmp: string;
  Btc: TPositionRow;
begin
  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'bitcoin';
  P.OccurredOn := '2026-01-01 10:00';
  P.CurID := DefaultBaseCur;
  P.BaseCurID := DefaultBaseCur;
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 10000000000;
  FApp.SaveBuy(P, BuyID);

  S := Default(TSale);
  S.PortfolioID := FApp.DefaultPortfolioID;
  S.CoinID := 'bitcoin';
  S.OccurredOn := '2026-01-01 11:00';
  S.CurID := DefaultBaseCur;
  S.BaseCurID := DefaultBaseCur;
  S.Rate := OneRate;
  S.Qty := 40000000;
  S.Price := 15000000000;
  SetLength(Picks, 1);
  Picks[0].PurchaseID := BuyID;
  Picks[0].Qty := 40000000;
  FApp.SaveSell(S, Picks, SellID);

  Tmp := TempPath('x1_saved.csv');
  WriteUtf8File(Tmp, 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Сумма (USD)' + #13#10 +
    '2026-01-01,12:00,Sell,BTC,0.7,200,USD,140' + #13#10 +
    '2026-01-01,13:00,Sell,BTC,0.5,200,USD,100' + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('импорт завершён', Res.Outcome = cioDone);
    AssertEquals('покупок при импорте', 0, Res.Purchases);
    AssertEquals('продаж при импорте', 1, Res.Sales);
    AssertEquals('ошибок', 1, Length(Res.Issues));
    AssertEquals('код X2', 'X2', Res.Issues[0].Code);
    AssertEquals('нехватка с учётом ручного списания',
      'недостаточно остатка: не хватает 0.1', Res.Issues[0].Text);
    Btc := FindPosition('bitcoin');
    AssertEquals('остаток 0.1', Int64(10000000), Btc.Qty);
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestX1IgnoresLaterLot;
var
  Res: TCsvImportResult;
  Tmp: string;
  Btc: TPositionRow;
begin
  Tmp := TempPath('x1_later.csv');
  WriteUtf8File(Tmp, 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Сумма (USD)' + #13#10 +
    '2026-02-01,10:00,Sell,BTC,0.5,200,USD,100' + #13#10 +
    '2026-02-02,10:00,Buy,BTC,1,100,USD,100' + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('импорт завершён', Res.Outcome = cioDone);
    AssertEquals('покупок', 1, Res.Purchases);
    AssertEquals('продаж', 0, Res.Sales);
    AssertEquals('ошибок', 1, Length(Res.Issues));
    AssertEquals('код X2', 'X2', Res.Issues[0].Code);
    AssertEquals('партия позже продажи не используется',
      'недостаточно остатка: не хватает 0.5', Res.Issues[0].Text);
    Btc := FindPosition('bitcoin');
    AssertEquals('осталась только покупка', Int64(100000000), Btc.Qty);
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestQuoteEscapingFailedFile;
var
  Tmp, FailedPath, Body: string;
  Issues: TCsvImportIssues;
  Lines: TStringList;
begin
  Tmp := TempPath('escape_failed.csv');
  Issues := nil;
  AddCsvIssue(Issues, 2, 2, '1,2', 'R1', 'текст, "кавычка"');
  try
    WriteCsvFailedFile(Tmp, 'A,B', 2, Issues, FailedPath);
    Body := ReadFileText(FailedPath);
    Lines := TStringList.Create;
    try
      SplitCrLf(Copy(Body, 4, MaxInt), Lines);
      AssertEquals('значение с запятой и кавычкой экранировано',
        '1,2,"R1: текст, ""кавычка"""', Lines[1]);
    finally
      Lines.Free;
    end;
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestEmptyLinesNotCopied;
var
  Res: TCsvImportResult;
  Tmp, Body: string;
  Lines: TStringList;
begin
  Tmp := TempPath('empty_lines.csv');
  WriteUtf8File(Tmp, 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Сумма (USD)' + #13#10 + #13#10 +
    '2026-01-01,10:00,Buy,ZZZ,1,100,USD,100' + #13#10 + #13#10 +
    '2026-01-02,10:00,Buy,ZZZ,1,100,USD,100' + #13#10 + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('импорт завершён', Res.Outcome = cioDone);
    AssertEquals('ошибок', 2, Length(Res.Issues));
    Body := ReadFileText(CsvFailedPath(Tmp));
    Lines := TStringList.Create;
    try
      SplitCrLf(Copy(Body, 4, MaxInt), Lines);
      AssertEquals('пустые строки не копируются', 3, Lines.Count);
      AssertTrue('первая ошибка на месте', Pos('R1:', Lines[1]) > 0);
      AssertTrue('вторая ошибка на месте', Pos('R1:', Lines[2]) > 0);
    finally
      Lines.Free;
    end;
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestFailedWriteError;
var
  Res: TCsvImportResult;
  Tmp, FailedPath: string;
  Btc: TPositionRow;
begin
  Tmp := TempPath('write_error.csv');
  FailedPath := CsvFailedPath(Tmp);
  WriteUtf8File(Tmp, 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Сумма (USD)' + #13#10 +
    '2026-01-01,10:00,Buy,BTC,1,100,USD,100' + #13#10);
  CreateDir(FailedPath);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('данные сохранены', Res.Outcome = cioDone);
    AssertEquals('покупок', 1, Res.Purchases);
    AssertTrue('ошибка записи файла ошибок зафиксирована',
      Res.FailedWriteError <> '');
    AssertEquals('путь не показывается при ошибке записи', '', Res.FailedPath);
    Btc := FindPosition('bitcoin');
    AssertEquals('покупка в базе', Int64(100000000), Btc.Qty);
  finally
    if DirectoryExists(FailedPath) then
      RemoveDir(FailedPath);
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestFeeTooManyDecimalsV9;
var
  Res: TCsvImportResult;
  Tmp: string;
begin
  Tmp := TempPath('fee_v9.csv');
  WriteUtf8File(Tmp, 'Дата и время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Комиссия,Сумма (USD)' + #13#10 +
    '2026-01-01 10:00,Buy,BTC,1,100,USD,1.23456,101' + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('импорт завершён', Res.Outcome = cioDone);
    AssertEquals('покупок', 0, Res.Purchases);
    AssertEquals('ошибок', 1, Length(Res.Issues));
    AssertEquals('комиссия сверх 4 знаков — V9', 'V9', Res.Issues[0].Code);
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestUnclosedQuoteF2;
var
  Res: TCsvImportResult;
  Tmp: string;
begin
  Tmp := TempPath('unclosed_quote.csv');
  WriteUtf8File(Tmp, 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Сумма (USD)' + #13#10 +
    '2026-01-01,10:00,Buy,BTC,"1.0,100,USD,100' + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('отказ файла', Res.Outcome = cioFileRefused);
    AssertEquals('код F2', 'F2', Res.RefusalCode);
    AssertTrue(MsgUnclosedQuotePrefix + Res.Message,
      Pos('незакрытая кавычка', Res.Message) > 0);
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestQuoteOutsideFieldF2;
var
  Res: TCsvImportResult;
  Tmp: string;
begin
  Tmp := TempPath('quote_outside.csv');
  WriteUtf8File(Tmp, 'Дата,Время,Тип,Актив,Количество,Цена,Валюта цены,' +
    'Сумма (USD)' + #13#10 +
    '2026-01-01,10:00,Buy,BTC,1"5,100,USD,100' + #13#10);
  try
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    AssertTrue('отказ файла', Res.Outcome = cioFileRefused);
    AssertEquals('код F2', 'F2', Res.RefusalCode);
    AssertTrue(MsgQuoteOutsidePrefix + Res.Message,
      Pos('кавычка вне поля', Res.Message) > 0);
  finally
    CleanupTemp(Tmp);
  end;
end;

procedure TTestCsvImport.TestLargeImportPerformance;
var
  Res: TCsvImportResult;
  Tmp: string;
  Lines: TStringList;
  I: Integer;
  BaseT: TDateTime;
  StartT: TDateTime;
  ElapsedMs: Int64;
begin
  Tmp := TempPath('large_2400.csv');
  Lines := TStringList.Create;
  try
    Lines.Add('Дата и время,Тип,Актив,Количество,Цена,Валюта цены,Сумма (USD)');
    BaseT := EncodeDate(2026, 3, 1);
    for I := 0 to 1199 do
      Lines.Add(FormatDateTime('yyyy-mm-dd hh:nn', IncMinute(BaseT, I)) +
        ',Buy,BTC,1,100,USD,100');
    for I := 0 to 1199 do
      Lines.Add(FormatDateTime('yyyy-mm-dd hh:nn', IncMinute(BaseT, 1200 + I)) +
        ',Sell,BTC,1,100,USD,100');
    WriteUtf8File(Tmp, Lines.Text);
  finally
    Lines.Free;
  end;
  try
    StartT := Now;
    FApp.ImportCsv(Tmp, FApp.DefaultPortfolioID, Res);
    ElapsedMs := Round((Now - StartT) * MSecsPerDay);
    AssertTrue('импорт 2400 строк завершён', Res.Outcome = cioDone);
    AssertEquals('покупок', 1200, Res.Purchases);
    AssertEquals('продаж', 1200, Res.Sales);
    AssertEquals('ошибок нет', 0, Length(Res.Issues));
    AssertTrue(Format('импорт 2400 строк уложился в мягкий порог: %d мс',
      [ElapsedMs]), ElapsedMs < 10000);
  finally
    CleanupTemp(Tmp);
  end;
end;

initialization
  RegisterTest(TTestCsvImport);
end.
