unit CoreStore;

{$mode objfpc}{$H+}{$codepage utf8}

{ Хранилище SQLite через fcl-db (sqlite3conn, sqldb). Схема — spec/7-schema.dbml.
  Без LCL. Все записи — в транзакциях; ошибки целостности всплывают исключениями. }

interface

uses
  Classes, SysUtils, db, sqldb, sqlite3conn, sqlite3backup, CoreTypes;

function IsMycoinsDb(const APath: string; out AErr: string): Boolean;

type
  TStore = class
  private
    FConn: TSQLite3Connection;
    FTran: TSQLTransaction;
    FQ: TSQLQuery;
    FBatch: Boolean;
    procedure ExecDirect(const ASQL: string);
    procedure BeginTx;
    procedure EndTx;
    procedure AbortTx;
    function LastInsertID: Int64;
    procedure SetParam(const AName: string; const AValue: string); overload;
    procedure SetParam(const AName: string; AValue: Int64); overload;
    procedure BindPurchaseFields(const P: TPurchase);
    procedure BindSaleFields(const S: TSale);
    procedure ReadPortfolio(out P: TPortfolio);
    procedure ReadCoin(out C: TCoinRef);
    procedure ReadPurchase(out P: TPurchase);
    procedure ReadSale(out S: TSale);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Open(const APath: string);
    procedure Close;
    function SnapshotTo(const APath: string; out AErr: string): Boolean;

    { Пакетный режим: внутренние операции не закрывают транзакцию; один Commit
      в конце (раздел 5, шаги 7–8 ТЗ импорта CSV). }
    procedure BeginBatch;
    procedure CommitBatch;
    procedure RollbackBatch;

    function GetSetting(const AID, ADefault: string): string;
    procedure SetSetting(const AID, AValue: string);

    function ListPortfolios: TPortfolios;
    function GetPortfolio(AID: Int64; out P: TPortfolio): Boolean;
    function GetPortfolioByName(const AName: string; out P: TPortfolio): Boolean;
    function InsertPortfolio(const AName, ANote: string): Int64;

    function ListCurrencies: TCurRefs;
    function ListCoins: TCoinRefs;
    function FindCoin(const AID: string; out C: TCoinRef): Boolean;
    procedure UpsertCoin(const C: TCoinRef);
    function ListUsedCoins: TCoinRefs;
    procedure ImportCoins(const ACoins: TCoinRefs);

    function ListPurchases: TPurchases;
    function GetPurchase(AID: Int64; out P: TPurchase): Boolean;
    function InsertPurchase(const P: TPurchase): Int64;
    procedure UpdatePurchase(const P: TPurchase);
    procedure DeletePurchase(AID: Int64);

    function ListSales: TSales;
    function GetSale(AID: Int64; out S: TSale): Boolean;
    function InsertSale(const S: TSale): Int64;
    procedure UpdateSale(const S: TSale);
    function SaveSale(const S: TSale; const AUsages: TLotUsages): Int64;
    procedure DeleteSale(AID: Int64);

    function ListUsages(ASaleID: Int64): TLotUsages;
    function ListAllUsages: TLotUsages;
    function PurchaseUsedQty(APurchaseID: Int64; AExcludeSaleID: Int64): Int64;
    procedure ReplaceUsages(ASaleID: Int64; const AUss: TLotUsages);

    function ListQuotes: TQuotes;
    function GetQuote(const ACoinID, ACurID: string; out Q: TQuote): Boolean;
    procedure SaveQuote(const Q: TQuote);
    procedure SaveQuotes(const AQuotes: TQuotes);

    function GetFxRate(const ACurID, ABaseCurID: string; out R: TFxRate): Boolean;
    procedure SaveFxRate(const R: TFxRate);
    function GetLastFxFetchedAt: string;
  end;

implementation

const
  AccountTables: array [0..8] of string = (
    'portfolio', 'coinref', 'curref', 'purchase', 'sale', 'lotusage',
    'fxrate', 'quote', 'setting'
  );

  SchemaSQL: array [0..13] of string = (
    'CREATE TABLE IF NOT EXISTS portfolio ('
      + ' portfolio_id INTEGER PRIMARY KEY AUTOINCREMENT,'
      + ' name TEXT NOT NULL UNIQUE,'
      + ' note TEXT)',
    'CREATE TABLE IF NOT EXISTS coinref ('
      + ' coin_id TEXT PRIMARY KEY,'
      + ' symbol TEXT,'
      + ' name TEXT,'
      + ' icon_url TEXT)',
    'CREATE TABLE IF NOT EXISTS curref ('
      + ' cur_id TEXT PRIMARY KEY,'
      + ' cur_label TEXT)',
    'CREATE TABLE IF NOT EXISTS purchase ('
      + ' purchase_id INTEGER PRIMARY KEY AUTOINCREMENT,'
      + ' portfolio_id INTEGER NOT NULL REFERENCES portfolio(portfolio_id),'
      + ' coin_id TEXT NOT NULL REFERENCES coinref(coin_id),'
      + ' occurred_on TEXT NOT NULL,'
      + ' cur_id TEXT NOT NULL REFERENCES curref(cur_id),'
      + ' base_cur_id TEXT NOT NULL REFERENCES curref(cur_id),'
      + ' rate BIGINT NOT NULL,'
      + ' qty BIGINT NOT NULL,'
      + ' price BIGINT NOT NULL,'
      + ' fee BIGINT NOT NULL,'
      + ' note TEXT)',
    'CREATE TABLE IF NOT EXISTS sale ('
      + ' sale_id INTEGER PRIMARY KEY AUTOINCREMENT,'
      + ' portfolio_id INTEGER NOT NULL REFERENCES portfolio(portfolio_id),'
      + ' coin_id TEXT NOT NULL REFERENCES coinref(coin_id),'
      + ' occurred_on TEXT NOT NULL,'
      + ' cur_id TEXT NOT NULL REFERENCES curref(cur_id),'
      + ' base_cur_id TEXT NOT NULL REFERENCES curref(cur_id),'
      + ' rate BIGINT NOT NULL,'
      + ' qty BIGINT NOT NULL,'
      + ' price BIGINT NOT NULL,'
      + ' fee BIGINT NOT NULL,'
      + ' note TEXT)',
    'CREATE TABLE IF NOT EXISTS lotusage ('
      + ' sale_id INTEGER NOT NULL REFERENCES sale(sale_id),'
      + ' purchase_id INTEGER NOT NULL REFERENCES purchase(purchase_id),'
      + ' qty BIGINT NOT NULL,'
      + ' PRIMARY KEY (sale_id, purchase_id))',
    'CREATE TABLE IF NOT EXISTS fxrate ('
      + ' cur_id TEXT NOT NULL REFERENCES curref(cur_id),'
      + ' base_cur_id TEXT NOT NULL REFERENCES curref(cur_id),'
      + ' rate BIGINT NOT NULL,'
      + ' fetched_at TEXT,'
      + ' PRIMARY KEY (cur_id, base_cur_id))',
    'CREATE TABLE IF NOT EXISTS quote ('
      + ' coin_id TEXT NOT NULL REFERENCES coinref(coin_id),'
      + ' cur_id TEXT NOT NULL REFERENCES curref(cur_id),'
      + ' price BIGINT NOT NULL,'
      + ' fetched_at TEXT,'
      + ' PRIMARY KEY (coin_id, cur_id))',
    'CREATE TABLE IF NOT EXISTS setting ('
      + ' setting_id TEXT PRIMARY KEY,'
      + ' setting_value TEXT)',
    'CREATE INDEX IF NOT EXISTS idx_purchase_portfolio_coin ON purchase(portfolio_id, coin_id)',
    'CREATE INDEX IF NOT EXISTS idx_purchase_date ON purchase(occurred_on, purchase_id)',
    'CREATE INDEX IF NOT EXISTS idx_sale_portfolio_coin ON sale(portfolio_id, coin_id)',
    'CREATE INDEX IF NOT EXISTS idx_sale_date ON sale(occurred_on, sale_id)',
    'CREATE UNIQUE INDEX IF NOT EXISTS ux_coinref_symbol ON coinref(symbol)'
  );

  SeedCurrencies: array [0..3] of string = ('usd', 'eur', 'rub', 'byn');
  SeedCurLabels: array [0..3] of string =
    ('Доллар США', 'Евро', 'Российский рубль', 'Белорусский рубль');

resourcestring
  rsMissingTable = 'нет обязательной таблицы %s';

function IsMycoinsDb(const APath: string; out AErr: string): Boolean;
var
  C: TSQLite3Connection;
  T: TSQLTransaction;
  Q: TSQLQuery;
  Found: array [0..8] of Boolean;
  I: Integer;
  Name: string;
begin
  Result := False;
  AErr := '';
  for I := Low(Found) to High(Found) do
    Found[I] := False;
  C := TSQLite3Connection.Create(nil);
  T := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    C.DatabaseName := APath;
    C.OpenFlags := [sofReadOnly];
    C.Transaction := T;
    T.DataBase := C;
    Q.DataBase := C;
    Q.Transaction := T;
    try
      C.Open;
      T.StartTransaction;
      Q.SQL.Text := 'SELECT name FROM sqlite_master WHERE type = ''table''';
      Q.Open;
      while not Q.EOF do
      begin
        Name := LowerCase(Q.FieldByName('name').AsString);
        for I := 0 to High(AccountTables) do
          if Name = AccountTables[I] then
            Found[I] := True;
        Q.Next;
      end;
      Q.Close;
      T.Commit;
      for I := 0 to High(Found) do
        if not Found[I] then
        begin
          AErr := Format(rsMissingTable, [AccountTables[I]]);
          Exit;
        end;
      Result := True;
    except
      on E: Exception do
        AErr := E.Message;
    end;
  finally
    try
      if T.Active then
        T.Rollback;
    except
    end;
    Q.Free;
    T.Free;
    C.Free;
  end;
end;

{ TStore }

constructor TStore.Create;
begin
  inherited Create;
  FConn := TSQLite3Connection.Create(nil);
  FTran := TSQLTransaction.Create(nil);
  FQ := TSQLQuery.Create(nil);
  FBatch := False;
  FConn.Transaction := FTran;
  FTran.DataBase := FConn;
  FQ.DataBase := FConn;
  FQ.Transaction := FTran;
end;

destructor TStore.Destroy;
begin
  FQ.Free;
  FTran.Free;
  FConn.Free;
  inherited Destroy;
end;

procedure TStore.SetParam(const AName: string; const AValue: string);
begin
  FQ.Params.ParamByName(AName).AsString := AValue;
end;

procedure TStore.SetParam(const AName: string; AValue: Int64);
begin
  FQ.Params.ParamByName(AName).AsLargeInt := AValue;
end;

procedure TStore.ExecDirect(const ASQL: string);
begin
  FQ.Close;
  FQ.SQL.Text := ASQL;
  FQ.ExecSQL;
end;

procedure TStore.BeginTx;
begin
  if not FBatch then
    FTran.StartTransaction;
end;

procedure TStore.EndTx;
begin
  if not FBatch then
    FTran.Commit;
end;

procedure TStore.AbortTx;
begin
  if not FBatch then
    FTran.Rollback;
end;

procedure TStore.BeginBatch;
begin
  if FBatch then
    raise EAppError.Create('Транзакция импорта уже открыта');
  FTran.StartTransaction;
  FBatch := True;
end;

procedure TStore.CommitBatch;
begin
  if not FBatch then
    Exit;
  FTran.Commit;
  FBatch := False;
end;

procedure TStore.RollbackBatch;
begin
  if not FBatch then
    Exit;
  try
    if FTran.Active then
      FTran.Rollback;
  finally
    FBatch := False;
  end;
end;

function TStore.LastInsertID: Int64;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT last_insert_rowid() AS id';
  FQ.Open;
  try
    Result := FQ.FieldByName('id').AsLargeInt;
  finally
    FQ.Close;
  end;
end;

procedure TStore.ReadPortfolio(out P: TPortfolio);
begin
  P.ID := FQ.FieldByName('portfolio_id').AsLargeInt;
  P.Name := FQ.FieldByName('name').AsString;
  if FQ.FieldByName('note').IsNull then
    P.Note := ''
  else
    P.Note := FQ.FieldByName('note').AsString;
end;

procedure TStore.ReadCoin(out C: TCoinRef);
begin
  C.ID := FQ.FieldByName('coin_id').AsString;
  if FQ.FieldByName('symbol').IsNull then C.Symbol := '' else C.Symbol := FQ.FieldByName('symbol').AsString;
  if FQ.FieldByName('name').IsNull then C.Name := '' else C.Name := FQ.FieldByName('name').AsString;
  if FQ.FieldByName('icon_url').IsNull then C.IconURL := '' else C.IconURL := FQ.FieldByName('icon_url').AsString;
  C.MarketCap := 0;
end;

procedure TStore.ReadPurchase(out P: TPurchase);
begin
  P.ID := FQ.FieldByName('purchase_id').AsLargeInt;
  P.PortfolioID := FQ.FieldByName('portfolio_id').AsLargeInt;
  P.CoinID := FQ.FieldByName('coin_id').AsString;
  P.OccurredOn := FQ.FieldByName('occurred_on').AsString;
  P.CurID := FQ.FieldByName('cur_id').AsString;
  P.BaseCurID := FQ.FieldByName('base_cur_id').AsString;
  P.Rate := FQ.FieldByName('rate').AsLargeInt;
  P.Qty := FQ.FieldByName('qty').AsLargeInt;
  P.Price := FQ.FieldByName('price').AsLargeInt;
  P.Fee := FQ.FieldByName('fee').AsLargeInt;
  if FQ.FieldByName('note').IsNull then P.Note := '' else P.Note := FQ.FieldByName('note').AsString;
end;

procedure TStore.ReadSale(out S: TSale);
begin
  S.ID := FQ.FieldByName('sale_id').AsLargeInt;
  S.PortfolioID := FQ.FieldByName('portfolio_id').AsLargeInt;
  S.CoinID := FQ.FieldByName('coin_id').AsString;
  S.OccurredOn := FQ.FieldByName('occurred_on').AsString;
  S.CurID := FQ.FieldByName('cur_id').AsString;
  S.BaseCurID := FQ.FieldByName('base_cur_id').AsString;
  S.Rate := FQ.FieldByName('rate').AsLargeInt;
  S.Qty := FQ.FieldByName('qty').AsLargeInt;
  S.Price := FQ.FieldByName('price').AsLargeInt;
  S.Fee := FQ.FieldByName('fee').AsLargeInt;
  if FQ.FieldByName('note').IsNull then S.Note := '' else S.Note := FQ.FieldByName('note').AsString;
end;

procedure TStore.Open(const APath: string);
var
  I: Integer;
begin
  FConn.DatabaseName := APath;
  FConn.Open;
  { PRAGMA foreign_keys внутри транзакции SQLite игнорирует, поэтому включаем его
    до старта транзакции схемы — прямым вызовом на соединении. }
  FConn.ExecuteDirect('PRAGMA foreign_keys = ON');
  { ExecSQL сам стартует транзакцию (MaybeStartTransaction): всё выполняется в ней,
    в конце — один Commit. }
  try
    for I := 0 to High(SchemaSQL) do
      ExecDirect(SchemaSQL[I]);

    for I := 0 to High(SeedCurrencies) do
    begin
      FQ.Close;
      FQ.SQL.Text := 'INSERT OR IGNORE INTO curref(cur_id, cur_label) VALUES(:id, :lbl)';
      SetParam('id', SeedCurrencies[I]);
      SetParam('lbl', SeedCurLabels[I]);
      FQ.ExecSQL;
    end;
    FQ.Close;
    FQ.SQL.Text := 'INSERT OR IGNORE INTO portfolio(name) VALUES(:n)';
    SetParam('n', DefaultPortfolioName);
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO setting(setting_id, setting_value) VALUES(:id, :v)'
      + ' ON CONFLICT(setting_id) DO UPDATE SET setting_value = excluded.setting_value';
    SetParam('id', SettingVsCurrency);
    SetParam('v', DefaultBaseCur);
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'INSERT OR IGNORE INTO setting(setting_id, setting_value) VALUES(:id, :v)';
    SetParam('id', SettingCalcCur);
    SetParam('v', DefaultCalcCur);
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'INSERT OR IGNORE INTO setting(setting_id, setting_value) VALUES(:id, :v)';
    SetParam('id', SettingPortfolioID);
    SetParam('v', '0');
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'INSERT OR IGNORE INTO setting(setting_id, setting_value) VALUES(:id, :v)';
    SetParam('id', SettingSmallBalance);
    SetParam('v', FloatToStr(DefaultSmallBalance));
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'INSERT OR IGNORE INTO setting(setting_id, setting_value) VALUES(:id, :v)';
    SetParam('id', SettingHideSmallBalances);
    SetParam('v', DefaultHideSmallBalances);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

procedure TStore.Close;
begin
  FQ.Close;
  FBatch := False;
  if FConn.Connected then
    FConn.Close;
end;

function TStore.SnapshotTo(const APath: string; out AErr: string): Boolean;
var
  B: TSQLite3Backup;
begin
  AErr := '';
  B := TSQLite3Backup.Create;
  try
    Result := B.Backup(FConn, APath);
    if not Result then
      AErr := B.ErrorMessage;
  finally
    B.Free;
  end;
end;

{ Настройки }

function TStore.GetSetting(const AID, ADefault: string): string;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT setting_value FROM setting WHERE setting_id = :id';
  SetParam('id', AID);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := ADefault
    else
      Result := FQ.FieldByName('setting_value').AsString;
  finally
    FQ.Close;
    EndTx;
  end;
end;

procedure TStore.SetSetting(const AID, AValue: string);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO setting(setting_id, setting_value) VALUES(:id, :v)'
      + ' ON CONFLICT(setting_id) DO UPDATE SET setting_value = excluded.setting_value';
    SetParam('id', AID);
    SetParam('v', AValue);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

{ Портфели }

function TStore.ListPortfolios: TPortfolios;
var
  P: TPortfolio;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT portfolio_id, name, note FROM portfolio ORDER BY name';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      ReadPortfolio(P);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := P;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.GetPortfolio(AID: Int64; out P: TPortfolio): Boolean;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT portfolio_id, name, note FROM portfolio WHERE portfolio_id = :id';
  SetParam('id', AID);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := False
    else
    begin
      ReadPortfolio(P);
      Result := True;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.GetPortfolioByName(const AName: string; out P: TPortfolio): Boolean;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT portfolio_id, name, note FROM portfolio WHERE name = :n';
  SetParam('n', AName);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := False
    else
    begin
      ReadPortfolio(P);
      Result := True;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.InsertPortfolio(const AName, ANote: string): Int64;
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO portfolio(name, note) VALUES(:n, :nt)';
    SetParam('n', AName);
    SetParam('nt', ANote);
    FQ.ExecSQL;
    Result := LastInsertID;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

{ Валюты и монеты }

function TStore.ListCurrencies: TCurRefs;
var
  C: TCurRef;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT cur_id, cur_label FROM curref ORDER BY cur_id';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      C.ID := FQ.FieldByName('cur_id').AsString;
      C.CurLabel := FQ.FieldByName('cur_label').AsString;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := C;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.ListCoins: TCoinRefs;
var
  C: TCoinRef;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT coin_id, symbol, name, icon_url FROM coinref'
    + ' ORDER BY name COLLATE NOCASE, coin_id';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      ReadCoin(C);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := C;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.FindCoin(const AID: string; out C: TCoinRef): Boolean;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT coin_id, symbol, name, icon_url FROM coinref WHERE coin_id = :id';
  SetParam('id', AID);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := False
    else
    begin
      ReadCoin(C);
      Result := True;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.ListUsedCoins: TCoinRefs;
var
  C: TCoinRef;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT coin_id, symbol, name, icon_url FROM coinref'
    + ' WHERE coin_id IN (SELECT coin_id FROM purchase UNION SELECT coin_id FROM sale)'
    + ' ORDER BY coin_id';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      ReadCoin(C);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := C;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

procedure TStore.UpsertCoin(const C: TCoinRef);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO coinref(coin_id, symbol, name, icon_url)'
      + ' VALUES(:id, :sym, :nm, :ic)'
      + ' ON CONFLICT(coin_id) DO UPDATE SET symbol = excluded.symbol,'
      + ' name = excluded.name, icon_url = excluded.icon_url';
    SetParam('id', C.ID);
    SetParam('sym', C.Symbol);
    SetParam('nm', C.Name);
    SetParam('ic', C.IconURL);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

procedure TStore.ImportCoins(const ACoins: TCoinRefs);
var
  I: Integer;
begin
  BeginTx;
  try
    { Убрать из справочника устаревшие монеты, не вошедшие в новый список и не
      используемые сделками; их кэш котировок тоже не нужен. Делается до записи,
      чтобы освободить их тикеры. }
    FQ.Close;
    FQ.SQL.Text := 'CREATE TEMP TABLE IF NOT EXISTS coinref_loaded (coin_id TEXT PRIMARY KEY)';
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'DELETE FROM coinref_loaded';
    FQ.ExecSQL;
    for I := 0 to High(ACoins) do
    begin
      FQ.Close;
      FQ.SQL.Text := 'INSERT OR IGNORE INTO coinref_loaded(coin_id) VALUES(:id)';
      SetParam('id', ACoins[I].ID);
      FQ.ExecSQL;
    end;
    FQ.Close;
    FQ.SQL.Text := 'DELETE FROM quote'
      + ' WHERE coin_id NOT IN (SELECT coin_id FROM coinref_loaded)'
      + ' AND coin_id NOT IN (SELECT coin_id FROM purchase)'
      + ' AND coin_id NOT IN (SELECT coin_id FROM sale)';
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'DELETE FROM coinref'
      + ' WHERE coin_id NOT IN (SELECT coin_id FROM coinref_loaded)'
      + ' AND coin_id NOT IN (SELECT coin_id FROM purchase)'
      + ' AND coin_id NOT IN (SELECT coin_id FROM sale)';
    FQ.ExecSQL;
    { Тикеры загружаемых монет освобождаются: иначе перестановка тикеров внутри
      списка нарушит уникальный индекс ux_coinref_symbol. }
    FQ.Close;
    FQ.SQL.Text := 'UPDATE coinref SET symbol = NULL'
      + ' WHERE coin_id IN (SELECT coin_id FROM coinref_loaded)';
    FQ.ExecSQL;
    for I := 0 to High(ACoins) do
    begin
      FQ.Close;
      FQ.SQL.Text := 'INSERT INTO coinref(coin_id, symbol, name, icon_url)'
        + ' VALUES(:id, NULLIF(:sym, ''''), :nm, :ic)'
        + ' ON CONFLICT(coin_id) DO UPDATE SET symbol = excluded.symbol,'
        + ' name = excluded.name, icon_url = excluded.icon_url';
      SetParam('id', ACoins[I].ID);
      SetParam('sym', ACoins[I].Symbol);
      SetParam('nm', ACoins[I].Name);
      SetParam('ic', ACoins[I].IconURL);
      FQ.ExecSQL;
    end;
    FQ.Close;
    FQ.SQL.Text := 'DROP TABLE coinref_loaded';
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

{ Покупки }

function TStore.ListPurchases: TPurchases;
var
  P: TPurchase;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT purchase_id, portfolio_id, coin_id, occurred_on, cur_id,'
    + ' base_cur_id, rate, qty, price, fee, note FROM purchase';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      ReadPurchase(P);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := P;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.GetPurchase(AID: Int64; out P: TPurchase): Boolean;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT purchase_id, portfolio_id, coin_id, occurred_on, cur_id,'
    + ' base_cur_id, rate, qty, price, fee, note FROM purchase WHERE purchase_id = :id';
  SetParam('id', AID);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := False
    else
    begin
      ReadPurchase(P);
      Result := True;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

procedure TStore.BindPurchaseFields(const P: TPurchase);
begin
  SetParam('portfolio_id', P.PortfolioID);
  SetParam('coin_id', P.CoinID);
  SetParam('occurred_on', P.OccurredOn);
  SetParam('cur_id', P.CurID);
  SetParam('base_cur_id', P.BaseCurID);
  SetParam('rate', P.Rate);
  SetParam('qty', P.Qty);
  SetParam('price', P.Price);
  SetParam('fee', P.Fee);
  SetParam('note', P.Note);
end;

function TStore.InsertPurchase(const P: TPurchase): Int64;
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO purchase(portfolio_id, coin_id, occurred_on, cur_id,'
      + ' base_cur_id, rate, qty, price, fee, note)'
      + ' VALUES(:portfolio_id, :coin_id, :occurred_on, :cur_id,'
      + ' :base_cur_id, :rate, :qty, :price, :fee, :note)';
    BindPurchaseFields(P);
    FQ.ExecSQL;
    Result := LastInsertID;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

procedure TStore.UpdatePurchase(const P: TPurchase);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'UPDATE purchase SET portfolio_id = :portfolio_id, coin_id = :coin_id,'
      + ' occurred_on = :occurred_on, cur_id = :cur_id, base_cur_id = :base_cur_id,'
      + ' rate = :rate, qty = :qty, price = :price, fee = :fee, note = :note'
      + ' WHERE purchase_id = :purchase_id';
    BindPurchaseFields(P);
    SetParam('purchase_id', P.ID);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

procedure TStore.DeletePurchase(AID: Int64);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'DELETE FROM purchase WHERE purchase_id = :id';
    SetParam('id', AID);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

{ Продажи }

function TStore.ListSales: TSales;
var
  S: TSale;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT sale_id, portfolio_id, coin_id, occurred_on, cur_id,'
    + ' base_cur_id, rate, qty, price, fee, note FROM sale';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      ReadSale(S);
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := S;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.GetSale(AID: Int64; out S: TSale): Boolean;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT sale_id, portfolio_id, coin_id, occurred_on, cur_id,'
    + ' base_cur_id, rate, qty, price, fee, note FROM sale WHERE sale_id = :id';
  SetParam('id', AID);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := False
    else
    begin
      ReadSale(S);
      Result := True;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

procedure TStore.BindSaleFields(const S: TSale);
begin
  SetParam('portfolio_id', S.PortfolioID);
  SetParam('coin_id', S.CoinID);
  SetParam('occurred_on', S.OccurredOn);
  SetParam('cur_id', S.CurID);
  SetParam('base_cur_id', S.BaseCurID);
  SetParam('rate', S.Rate);
  SetParam('qty', S.Qty);
  SetParam('price', S.Price);
  SetParam('fee', S.Fee);
  SetParam('note', S.Note);
end;

function TStore.InsertSale(const S: TSale): Int64;
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO sale(portfolio_id, coin_id, occurred_on, cur_id,'
      + ' base_cur_id, rate, qty, price, fee, note)'
      + ' VALUES(:portfolio_id, :coin_id, :occurred_on, :cur_id,'
      + ' :base_cur_id, :rate, :qty, :price, :fee, :note)';
    BindSaleFields(S);
    FQ.ExecSQL;
    Result := LastInsertID;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

procedure TStore.UpdateSale(const S: TSale);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'UPDATE sale SET portfolio_id = :portfolio_id, coin_id = :coin_id,'
      + ' occurred_on = :occurred_on, cur_id = :cur_id, base_cur_id = :base_cur_id,'
      + ' rate = :rate, qty = :qty, price = :price, fee = :fee, note = :note'
      + ' WHERE sale_id = :sale_id';
    BindSaleFields(S);
    SetParam('sale_id', S.ID);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

function TStore.SaveSale(const S: TSale; const AUsages: TLotUsages): Int64;
var
  I: Integer;
  SaleID: Int64;
  U: TLotUsage;
begin
  BeginTx;
  try
    if S.ID <> 0 then
    begin
      SaleID := S.ID;
      FQ.Close;
      FQ.SQL.Text := 'UPDATE sale SET portfolio_id = :portfolio_id, coin_id = :coin_id,'
        + ' occurred_on = :occurred_on, cur_id = :cur_id, base_cur_id = :base_cur_id,'
        + ' rate = :rate, qty = :qty, price = :price, fee = :fee, note = :note'
        + ' WHERE sale_id = :sale_id';
      BindSaleFields(S);
      SetParam('sale_id', SaleID);
      FQ.ExecSQL;
      FQ.Close;
      FQ.SQL.Text := 'DELETE FROM lotusage WHERE sale_id = :id';
      SetParam('id', SaleID);
      FQ.ExecSQL;
    end
    else
    begin
      FQ.Close;
      FQ.SQL.Text := 'INSERT INTO sale(portfolio_id, coin_id, occurred_on, cur_id,'
        + ' base_cur_id, rate, qty, price, fee, note)'
        + ' VALUES(:portfolio_id, :coin_id, :occurred_on, :cur_id,'
        + ' :base_cur_id, :rate, :qty, :price, :fee, :note)';
      BindSaleFields(S);
      FQ.ExecSQL;
      SaleID := LastInsertID;
    end;

    for I := 0 to High(AUsages) do
    begin
      U := AUsages[I];
      FQ.Close;
      FQ.SQL.Text := 'INSERT INTO lotusage(sale_id, purchase_id, qty)'
        + ' VALUES(:sid, :pid, :qty)';
      SetParam('sid', SaleID);
      SetParam('pid', U.PurchaseID);
      SetParam('qty', U.Qty);
      FQ.ExecSQL;
    end;

    EndTx;
    Result := SaleID;
  except
    AbortTx;
    raise;
  end;
end;

procedure TStore.DeleteSale(AID: Int64);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'DELETE FROM lotusage WHERE sale_id = :id';
    SetParam('id', AID);
    FQ.ExecSQL;
    FQ.Close;
    FQ.SQL.Text := 'DELETE FROM sale WHERE sale_id = :id';
    SetParam('id', AID);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

{ Списания }

function TStore.ListUsages(ASaleID: Int64): TLotUsages;
var
  U: TLotUsage;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT sale_id, purchase_id, qty FROM lotusage WHERE sale_id = :id';
  SetParam('id', ASaleID);
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      U.SaleID := FQ.FieldByName('sale_id').AsLargeInt;
      U.PurchaseID := FQ.FieldByName('purchase_id').AsLargeInt;
      U.Qty := FQ.FieldByName('qty').AsLargeInt;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := U;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.ListAllUsages: TLotUsages;
var
  U: TLotUsage;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT sale_id, purchase_id, qty FROM lotusage';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      U.SaleID := FQ.FieldByName('sale_id').AsLargeInt;
      U.PurchaseID := FQ.FieldByName('purchase_id').AsLargeInt;
      U.Qty := FQ.FieldByName('qty').AsLargeInt;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := U;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.PurchaseUsedQty(APurchaseID: Int64; AExcludeSaleID: Int64): Int64;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT COALESCE(SUM(qty), 0) AS s FROM lotusage'
    + ' WHERE purchase_id = :pid AND sale_id <> :sid';
  SetParam('pid', APurchaseID);
  SetParam('sid', AExcludeSaleID);
  BeginTx;
  try
    FQ.Open;
    Result := FQ.FieldByName('s').AsLargeInt;
  finally
    FQ.Close;
    EndTx;
  end;
end;

procedure TStore.ReplaceUsages(ASaleID: Int64; const AUss: TLotUsages);
var
  I: Integer;
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'DELETE FROM lotusage WHERE sale_id = :id';
    SetParam('id', ASaleID);
    FQ.ExecSQL;
    for I := 0 to High(AUss) do
    begin
      FQ.Close;
      FQ.SQL.Text := 'INSERT INTO lotusage(sale_id, purchase_id, qty)'
        + ' VALUES(:sid, :pid, :qty)';
      SetParam('sid', ASaleID);
      SetParam('pid', AUss[I].PurchaseID);
      SetParam('qty', AUss[I].Qty);
      FQ.ExecSQL;
    end;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

{ Котировки }

function TStore.ListQuotes: TQuotes;
var
  Q: TQuote;
begin
  Result := nil;
  FQ.Close;
  FQ.SQL.Text := 'SELECT coin_id, cur_id, price, fetched_at FROM quote';
  BeginTx;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      Q.CoinID := FQ.FieldByName('coin_id').AsString;
      Q.CurID := FQ.FieldByName('cur_id').AsString;
      Q.Price := FQ.FieldByName('price').AsLargeInt;
      if FQ.FieldByName('fetched_at').IsNull then Q.FetchedAt := '' else Q.FetchedAt := FQ.FieldByName('fetched_at').AsString;
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := Q;
      FQ.Next;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

function TStore.GetQuote(const ACoinID, ACurID: string; out Q: TQuote): Boolean;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT coin_id, cur_id, price, fetched_at FROM quote'
    + ' WHERE coin_id = :cid AND cur_id = :cur';
  SetParam('cid', ACoinID);
  SetParam('cur', ACurID);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := False
    else
    begin
      Q.CoinID := FQ.FieldByName('coin_id').AsString;
      Q.CurID := FQ.FieldByName('cur_id').AsString;
      Q.Price := FQ.FieldByName('price').AsLargeInt;
      if FQ.FieldByName('fetched_at').IsNull then Q.FetchedAt := '' else Q.FetchedAt := FQ.FieldByName('fetched_at').AsString;
      Result := True;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

procedure TStore.SaveQuote(const Q: TQuote);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO quote(coin_id, cur_id, price, fetched_at)'
      + ' VALUES(:cid, :cur, :price, :fetched)'
      + ' ON CONFLICT(coin_id, cur_id) DO UPDATE SET price = excluded.price,'
      + ' fetched_at = excluded.fetched_at';
    SetParam('cid', Q.CoinID);
    SetParam('cur', Q.CurID);
    SetParam('price', Q.Price);
    SetParam('fetched', Q.FetchedAt);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

procedure TStore.SaveQuotes(const AQuotes: TQuotes);
var
  I: Integer;
begin
  if Length(AQuotes) = 0 then
    Exit;
  BeginTx;
  try
    for I := 0 to High(AQuotes) do
    begin
      FQ.Close;
      FQ.SQL.Text := 'INSERT INTO quote(coin_id, cur_id, price, fetched_at)'
        + ' VALUES(:cid, :cur, :price, :fetched)'
        + ' ON CONFLICT(coin_id, cur_id) DO UPDATE SET price = excluded.price,'
        + ' fetched_at = excluded.fetched_at';
      SetParam('cid', AQuotes[I].CoinID);
      SetParam('cur', AQuotes[I].CurID);
      SetParam('price', AQuotes[I].Price);
      SetParam('fetched', AQuotes[I].FetchedAt);
      FQ.ExecSQL;
    end;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

{ Курсы }

function TStore.GetFxRate(const ACurID, ABaseCurID: string; out R: TFxRate): Boolean;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT cur_id, base_cur_id, rate, fetched_at FROM fxrate'
    + ' WHERE cur_id = :cur AND base_cur_id = :base';
  SetParam('cur', ACurID);
  SetParam('base', ABaseCurID);
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF then
      Result := False
    else
    begin
      R.CurID := FQ.FieldByName('cur_id').AsString;
      R.BaseCurID := FQ.FieldByName('base_cur_id').AsString;
      R.Rate := FQ.FieldByName('rate').AsLargeInt;
      if FQ.FieldByName('fetched_at').IsNull then R.FetchedAt := '' else R.FetchedAt := FQ.FieldByName('fetched_at').AsString;
      Result := True;
    end;
  finally
    FQ.Close;
    EndTx;
  end;
end;

procedure TStore.SaveFxRate(const R: TFxRate);
begin
  BeginTx;
  try
    FQ.Close;
    FQ.SQL.Text := 'INSERT INTO fxrate(cur_id, base_cur_id, rate, fetched_at)'
      + ' VALUES(:cur, :base, :rate, :fetched)'
      + ' ON CONFLICT(cur_id, base_cur_id) DO UPDATE SET rate = excluded.rate,'
      + ' fetched_at = excluded.fetched_at';
    SetParam('cur', R.CurID);
    SetParam('base', R.BaseCurID);
    SetParam('rate', R.Rate);
    SetParam('fetched', R.FetchedAt);
    FQ.ExecSQL;
    EndTx;
  except
    AbortTx;
    raise;
  end;
end;

function TStore.GetLastFxFetchedAt: string;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT MAX(fetched_at) AS f FROM fxrate WHERE fetched_at IS NOT NULL';
  BeginTx;
  try
    FQ.Open;
    if FQ.EOF or FQ.FieldByName('f').IsNull then
      Result := ''
    else
      Result := FQ.FieldByName('f').AsString;
  finally
    FQ.Close;
    EndTx;
  end;
end;

end.
