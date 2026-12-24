unit TestStore;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, sqldb, sqlite3conn, CoreTypes, CoreApp;

type
  TTestStore = class(TTestCase)
  private
    FApp: TCoreApp;
    FDbPath: string;
    procedure ImportBitcoin;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestDefaults;
    procedure TestCalcCurrencySetting;
    procedure TestHideSmallBalancesSetting;
    procedure TestPurchaseValidation;
    procedure TestBuySellRoundtrip;
    procedure TestSaleValidation;
    procedure TestDeleteUsedPurchase;
    procedure TestImportCoinsKeepsUsed;
    procedure TestSymbolIsUnique;
    procedure TestImportCoinsConflictKeepsCatalog;
    procedure TestImportCoinsHigherCapWinsCatalogTicker;
    procedure TestImportCoinsFreedTickerNextUpdate;
    procedure TestImportEmptyKeepsUsedClearsUnused;
    procedure TestImportCoinsEmptyStoredSymbols;
  end;

implementation

procedure TTestStore.ImportBitcoin;
var
  Coins: TCoinRefs;
begin
  SetLength(Coins, 1);
  Coins[0].ID := 'bitcoin';
  Coins[0].Symbol := 'btc';
  Coins[0].Name := 'Bitcoin';
  Coins[0].IconURL := '';
  Coins[0].MarketCap := 1000000000000;
  AssertEquals('загружена одна монета', 1, FApp.ImportCoins(Coins));
end;

procedure TTestStore.TestSymbolIsUnique;
var
  Conn: TSQLite3Connection;
  Tr: TSQLTransaction;
  Refused: Boolean;
  Msg: string;
begin
  ImportBitcoin;
  Conn := TSQLite3Connection.Create(nil);
  Tr := TSQLTransaction.Create(nil);
  try
    Conn.DatabaseName := FDbPath;
    Conn.Transaction := Tr;
    Tr.DataBase := Conn;
    Conn.Open;
    Tr.StartTransaction;
    Refused := False;
    Msg := '';
    try
      Conn.ExecuteDirect('INSERT INTO coinref(coin_id, symbol) VALUES(''other'', ''btc'')');
      Tr.Commit;
    except
      on E: Exception do
      begin
        Refused := True;
        Msg := E.Message;
        Tr.Rollback;
      end;
    end;
    AssertTrue('второй тикер btc отклонён индексом', Refused);
    AssertTrue('ошибка индекса UNIQUE', Pos('UNIQUE', UpperCase(Msg)) > 0);
    AssertTrue('ошибка называет coinref.symbol или индекс',
      (Pos('coinref.symbol', Msg) > 0) or (Pos('ux_coinref_symbol', Msg) > 0));
  finally
    Tr.Free;
    Conn.Free;
  end;
end;

procedure TTestStore.TestImportCoinsConflictKeepsCatalog;
var
  Coins, List: TCoinRefs;
  P: TPurchase;
  BuyID: Int64;
  I: Integer;
  Count: Integer;
  HasOne, HasTwo, HasThree: Boolean;

  procedure MakePurchase(const ACoinID: string);
  begin
    P := Default(TPurchase);
    P.PortfolioID := FApp.DefaultPortfolioID;
    P.CoinID := ACoinID;
    P.OccurredOn := '2024-01-01 00:00';
    P.CurID := 'usd';
    P.BaseCurID := 'usd';
    P.Rate := OneRate;
    P.Qty := 100000000;
    P.Price := 100000000;
    FApp.SaveBuy(P, BuyID);
  end;

begin
  SetLength(Coins, 3);
  Coins[0].ID := 'coin-one';
  Coins[0].Symbol := 'one';
  Coins[0].Name := 'One';
  Coins[0].IconURL := '';
  Coins[0].MarketCap := 100000000;
  Coins[1].ID := 'coin-two';
  Coins[1].Symbol := 'two';
  Coins[1].Name := 'Two';
  Coins[1].IconURL := '';
  Coins[1].MarketCap := 100000000;
  Coins[2].ID := 'coin-three';
  Coins[2].Symbol := 'three';
  Coins[2].Name := 'Three';
  Coins[2].IconURL := '';
  Coins[2].MarketCap := 100000000;
  AssertEquals('начальный справочник загружен', 3, FApp.ImportCoins(Coins));
  MakePurchase('coin-one');
  MakePurchase('coin-two');

  { coin-one не загружается и держит тикер one из справочника. coin-two в сделках
    претендует на one, но он занят coin-one, поэтому сохраняет свой тикер two.
    coin-three в сделках не используется и пропускается как занятый тикером one. }
  SetLength(Coins, 2);
  Coins[0].ID := 'coin-two';
  Coins[0].Symbol := 'one';
  Coins[0].Name := 'Two New';
  Coins[0].MarketCap := 200000000;
  Coins[1].ID := 'coin-three';
  Coins[1].Symbol := 'one';
  Coins[1].Name := 'Three New';
  Coins[1].MarketCap := 100000000;
  Count := FApp.ImportCoins(Coins);
  AssertEquals('обновление выполнено, обе монеты из сделок сохранены', 2, Count);

  List := FApp.ListCoins;
  AssertEquals('неиспользуемая монета удалена', 2, Length(List));
  HasOne := False;
  HasTwo := False;
  HasThree := False;
  for I := 0 to High(List) do
  begin
    if List[I].ID = 'coin-one' then
    begin
      HasOne := True;
      AssertEquals('coin-one сохранила тикер из справочника', 'one', List[I].Symbol);
    end
    else if List[I].ID = 'coin-two' then
    begin
      HasTwo := True;
      AssertEquals('coin-two сохранила тикер из справочника', 'two', List[I].Symbol);
    end
    else if List[I].ID = 'coin-three' then
      HasThree := True;
  end;
  AssertTrue('coin-one сохранена', HasOne);
  AssertTrue('coin-two сохранена', HasTwo);
  AssertFalse('coin-three с занятым тикером пропущена и удалена', HasThree);
end;

procedure TTestStore.TestImportCoinsHigherCapWinsCatalogTicker;
var
  Coins, List: TCoinRefs;
  P: TPurchase;
  BuyID: Int64;
  I: Integer;
  SymOne, SymTwo: string;

  procedure MakePurchase(const ACoinID: string);
  begin
    P := Default(TPurchase);
    P.PortfolioID := FApp.DefaultPortfolioID;
    P.CoinID := ACoinID;
    P.OccurredOn := '2024-01-01 00:00';
    P.CurID := 'usd';
    P.BaseCurID := 'usd';
    P.Rate := OneRate;
    P.Qty := 100000000;
    P.Price := 100000000;
    FApp.SaveBuy(P, BuyID);
  end;

begin
  SetLength(Coins, 2);
  Coins[0].ID := 'coin-one';
  Coins[0].Symbol := 'one';
  Coins[0].Name := 'One';
  Coins[0].IconURL := '';
  Coins[0].MarketCap := 100000000;
  Coins[1].ID := 'coin-two';
  Coins[1].Symbol := 'two';
  Coins[1].Name := 'Two';
  Coins[1].IconURL := '';
  Coins[1].MarketCap := 100000000;
  AssertEquals('начальный справочник загружен', 2, FApp.ImportCoins(Coins));
  MakePurchase('coin-one');
  MakePurchase('coin-two');

  SetLength(Coins, 2);
  Coins[0].ID := 'coin-one';
  Coins[0].Symbol := 'same';
  Coins[0].Name := 'One New';
  Coins[0].MarketCap := 100000000;
  Coins[1].ID := 'coin-two';
  Coins[1].Symbol := 'same';
  Coins[1].Name := 'Two New';
  Coins[1].MarketCap := 200000000;
  AssertEquals('обновление выполнено', 2, FApp.ImportCoins(Coins));

  List := FApp.ListCoins;
  AssertEquals('обе монеты в справочнике', 2, Length(List));
  SymOne := '';
  SymTwo := '';
  for I := 0 to High(List) do
    if List[I].ID = 'coin-one' then SymOne := List[I].Symbol
    else if List[I].ID = 'coin-two' then SymTwo := List[I].Symbol;
  AssertEquals('coin-one сохранила тикер из справочника', 'one', SymOne);
  AssertEquals('coin-two получила тикер каталога', 'same', SymTwo);
end;

procedure TTestStore.TestImportCoinsFreedTickerNextUpdate;
var
  Coins, List: TCoinRefs;
  P: TPurchase;
  BuyID: Int64;
  SymA, SymB: string;

  procedure MakePurchase(const ACoinID: string);
  begin
    P := Default(TPurchase);
    P.PortfolioID := FApp.DefaultPortfolioID;
    P.CoinID := ACoinID;
    P.OccurredOn := '2024-01-01 00:00';
    P.CurID := 'usd';
    P.BaseCurID := 'usd';
    P.Rate := OneRate;
    P.Qty := 100000000;
    P.Price := 100000000;
    FApp.SaveBuy(P, BuyID);
  end;

  procedure ReadSymbols(out A, B: string);
  var
    K: Integer;
  begin
    A := '';
    B := '';
    List := FApp.ListCoins;
    for K := 0 to High(List) do
      if List[K].ID = 'coin-a' then A := List[K].Symbol
      else if List[K].ID = 'coin-b' then B := List[K].Symbol;
  end;

begin
  SetLength(Coins, 2);
  Coins[0].ID := 'coin-a';
  Coins[0].Symbol := 'old';
  Coins[0].Name := 'A';
  Coins[0].IconURL := '';
  Coins[0].MarketCap := 100000000;
  Coins[1].ID := 'coin-b';
  Coins[1].Symbol := 'bbb';
  Coins[1].Name := 'B';
  Coins[1].IconURL := '';
  Coins[1].MarketCap := 100000000;
  AssertEquals('начальный справочник загружен', 2, FApp.ImportCoins(Coins));
  MakePurchase('coin-a');
  MakePurchase('coin-b');

  SetLength(Coins, 2);
  Coins[0].ID := 'coin-a';
  Coins[0].Symbol := 'new';
  Coins[0].Name := 'A New';
  Coins[0].MarketCap := 100000000;
  Coins[1].ID := 'coin-b';
  Coins[1].Symbol := 'old';
  Coins[1].Name := 'B New';
  Coins[1].MarketCap := 200000000;
  AssertEquals('первое обновление выполнено', 2, FApp.ImportCoins(Coins));
  ReadSymbols(SymA, SymB);
  AssertEquals('первое обновление: coin-a получила тикер каталога', 'new', SymA);
  AssertEquals('первое обновление: coin-b сохранила тикер из справочника',
    'bbb', SymB);

  AssertEquals('второе обновление выполнено', 2, FApp.ImportCoins(Coins));
  ReadSymbols(SymA, SymB);
  AssertEquals('второе обновление: тикер coin-a не меняется', 'new', SymA);
  AssertEquals('второе обновление: coin-b получила освобождённый тикер',
    'old', SymB);
end;

procedure TTestStore.TestImportEmptyKeepsUsedClearsUnused;
var
  Coins, List: TCoinRefs;
  P: TPurchase;
  BuyID: Int64;
  Count: Integer;
  HasUsed, HasUnused: Boolean;
  I: Integer;
begin
  SetLength(Coins, 2);
  Coins[0].ID := 'used-coin';
  Coins[0].Symbol := 'used';
  Coins[0].Name := 'Used';
  Coins[0].IconURL := '';
  Coins[0].MarketCap := 100000000;
  Coins[1].ID := 'unused-coin';
  Coins[1].Symbol := 'unused';
  Coins[1].Name := 'Unused';
  Coins[1].IconURL := '';
  Coins[1].MarketCap := 100000000;
  AssertEquals('начальный справочник загружен', 2, FApp.ImportCoins(Coins));

  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'used-coin';
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 100000000;
  FApp.SaveBuy(P, BuyID);

  Count := FApp.ImportCoins(nil);
  AssertEquals('в отборе осталась используемая монета', 1, Count);
  List := FApp.ListCoins;
  AssertEquals('осталась только используемая монета', 1, Length(List));
  HasUsed := False;
  HasUnused := False;
  for I := 0 to High(List) do
    if List[I].ID = 'used-coin' then HasUsed := True
    else if List[I].ID = 'unused-coin' then HasUnused := True;
  AssertTrue('используемая монета сохранена', HasUsed);
  AssertFalse('неиспользуемая монета удалена', HasUnused);
end;

procedure TTestStore.TestImportCoinsEmptyStoredSymbols;
var
  Conn: TSQLite3Connection;
  Tr: TSQLTransaction;
  List: TCoinRefs;
  Pid: Int64;
  Count, I: Integer;
  HasFirst, HasSecond: Boolean;
begin
  Pid := FApp.DefaultPortfolioID;
  FApp.Close;
  Conn := TSQLite3Connection.Create(nil);
  Tr := TSQLTransaction.Create(nil);
  try
    Conn.DatabaseName := FDbPath;
    Conn.Transaction := Tr;
    Tr.DataBase := Conn;
    Conn.Open;
    Tr.StartTransaction;
    Conn.ExecuteDirect('INSERT INTO coinref(coin_id, symbol, name, icon_url)'
      + ' VALUES(''coin-empty-1'', NULL, ''Empty 1'', '''')');
    Conn.ExecuteDirect('INSERT INTO coinref(coin_id, symbol, name, icon_url)'
      + ' VALUES(''coin-empty-2'', '''', ''Empty 2'', '''')');
    Conn.ExecuteDirect('INSERT INTO purchase(portfolio_id, coin_id, occurred_on,'
      + ' cur_id, base_cur_id, rate, qty, price, fee, note) VALUES('
      + IntToStr(Pid) + ', ''coin-empty-1'', ''2024-01-01 00:00'', ''usd'','
      + ' ''usd'', 100000000, 100000000, 100000000, 0, '''')');
    Conn.ExecuteDirect('INSERT INTO purchase(portfolio_id, coin_id, occurred_on,'
      + ' cur_id, base_cur_id, rate, qty, price, fee, note) VALUES('
      + IntToStr(Pid) + ', ''coin-empty-2'', ''2024-01-01 00:00'', ''usd'','
      + ' ''usd'', 100000000, 100000000, 100000000, 0, '''')');
    Tr.Commit;
    Conn.Close;
  finally
    Tr.Free;
    Conn.Free;
  end;

  FApp.Open(FDbPath);
  Count := FApp.ImportCoins(nil);
  AssertEquals('обе монеты из сделок остались в отборе', 2, Count);
  List := FApp.ListCoins;
  AssertEquals('обе монеты с пустым тикером сохранены', 2, Length(List));
  HasFirst := False;
  HasSecond := False;
  for I := 0 to High(List) do
  begin
    AssertEquals('пустой тикер читается как пустая строка', '', List[I].Symbol);
    if List[I].ID = 'coin-empty-1' then HasFirst := True
    else if List[I].ID = 'coin-empty-2' then HasSecond := True;
  end;
  AssertTrue('coin-empty-1 сохранена', HasFirst);
  AssertTrue('coin-empty-2 сохранена', HasSecond);
end;

procedure TTestStore.SetUp;
begin
  FDbPath := GetTempDir + 'mycoins_test_' + IntToStr(Random(1000000000)) + '.db';
  FApp := TCoreApp.Create;
  FApp.Open(FDbPath);
end;

procedure TTestStore.TearDown;
begin
  FApp.Close;
  FApp.Free;
  if FileExists(FDbPath) then
    DeleteFile(FDbPath);
end;

procedure TTestStore.TestDefaults;
begin
  AssertEquals('vs_currency по умолчанию', 'usd', FApp.GetVsCurrency);
  AssertEquals('calc_cur_id по умолчанию', 'usd', FApp.GetCalcCurrency);
  AssertEquals('порог по умолчанию', 0.1, FApp.GetSmallBalanceThreshold, 1e-9);
  AssertFalse('признак малых остатков выключен по умолчанию', FApp.GetHideSmallBalances);
  AssertTrue('портфель «Основной» создан', FApp.DefaultPortfolioID > 0);
  AssertTrue('валюты заполнены', Length(FApp.ListCurrencies) >= 2);
end;

procedure TTestStore.TestCalcCurrencySetting;
var
  Last: string;
begin
  FApp.SetCalcCurrency('byn');
  AssertEquals('валюта расчёта сохранена', 'byn', FApp.GetCalcCurrency);
  FApp.SetFxRate('usd', 'byn', 320000000);
  Last := FApp.GetLastFxFetchedAt;
  AssertEquals('время получения курса в UTC ISO-8601', 20, Length(Last));
  AssertEquals('суффикс UTC', 'Z', Copy(Last, 20, 1));
  try
    FApp.SetCalcCurrency('eur');
    Fail('eur недопустим как валюта расчёта');
  except
    on E: EAppError do
      AssertTrue('текст о валюте расчёта', Pos('usd или byn', E.Message) > 0);
  end;
end;

procedure TTestStore.TestHideSmallBalancesSetting;
begin
  FApp.SetHideSmallBalances(True);
  FApp.Close;
  FApp.Open(FDbPath);
  AssertTrue('признак сохраняется между открытиями', FApp.GetHideSmallBalances);
  FApp.SetHideSmallBalances(False);
  AssertFalse('признак сбрасывается', FApp.GetHideSmallBalances);
end;

procedure TTestStore.TestPurchaseValidation;
var
  P: TPurchase;
  BuyID: Int64;
begin
  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'unknown-coin';
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 100000000;
  try
    FApp.SaveBuy(P, BuyID);
    Fail('монета вне справочника должна отклоняться');
  except
    on E: EAppError do
      AssertTrue('текст о справочнике', Pos('справочник', E.Message) > 0);
  end;

  ImportBitcoin;
  P.CoinID := 'bitcoin';
  P.Rate := 2 * OneRate;
  try
    FApp.SaveBuy(P, BuyID);
    Fail('для usd курс должен быть 1');
  except
    on E: EAppError do
      AssertTrue('текст о курсе', Pos('курс равен 1', E.Message) > 0);
  end;
end;

procedure TTestStore.TestBuySellRoundtrip;
var
  P: TPurchase;
  S: TSale;
  Picks: TLotPicks;
  BuyID, SellID: Int64;
  Pos: TPositionRows;
begin
  ImportBitcoin;
  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'bitcoin';
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := 100000000;          // 1 BTC
  P.Price := 5000000000000;    // 50000 usd
  FApp.SaveBuy(P, BuyID);
  AssertTrue('покупка сохранена', BuyID > 0);

  S := Default(TSale);
  S.PortfolioID := FApp.DefaultPortfolioID;
  S.CoinID := 'bitcoin';
  S.OccurredOn := '2024-02-01 00:00';
  S.CurID := 'usd';
  S.BaseCurID := 'usd';
  S.Rate := OneRate;
  S.Qty := 50000000;           // 0.5 BTC
  S.Price := 6000000000000;    // 60000 usd
  SetLength(Picks, 1);
  Picks[0].PurchaseID := BuyID;
  Picks[0].Qty := 50000000;
  FApp.SaveSell(S, Picks, SellID);
  AssertTrue('продажа сохранена', SellID > 0);

  Pos := FApp.GetPositions(0, 'usd');
  AssertEquals('одна позиция', 1, Length(Pos));
  AssertEquals('остаток', Int64(50000000), Pos[0].Qty);
  AssertEquals('P&L продажи', 5000.0, Pos[0].Ops[High(Pos[0].Ops)].PnL, 1e-6);
end;

procedure TTestStore.TestSaleValidation;
var
  P: TPurchase;
  S: TSale;
  Picks: TLotPicks;
  BuyID, SellID: Int64;
begin
  ImportBitcoin;
  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'bitcoin';
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 5000000000000;
  FApp.SaveBuy(P, BuyID);

  S := Default(TSale);
  S.PortfolioID := FApp.DefaultPortfolioID;
  S.CoinID := 'bitcoin';
  S.OccurredOn := '2024-02-01 00:00';
  S.CurID := 'usd';
  S.BaseCurID := 'usd';
  S.Rate := OneRate;
  S.Qty := 200000000;          // 2 BTC — больше остатка
  S.Price := 6000000000000;
  SetLength(Picks, 1);
  Picks[0].PurchaseID := BuyID;
  Picks[0].Qty := 200000000;
  try
    FApp.SaveSell(S, Picks, SellID);
    Fail('продажа больше остатка должна падать');
  except
    on E: EAppError do
      AssertTrue('текст об остатке', Pos('остаток', E.Message) > 0);
  end;

  S.Qty := 50000000;
  S.Price := 6000000000000;
  SetLength(Picks, 2);
  Picks[0].PurchaseID := BuyID;
  Picks[0].Qty := 25000000;
  Picks[1].PurchaseID := BuyID;
  Picks[1].Qty := 25000000;
  try
    FApp.SaveSell(S, Picks, SellID);
    Fail('повтор партии в списании должен падать');
  except
    on E: EAppError do
      AssertTrue('текст о дубле партии', Pos('дважды', E.Message) > 0);
  end;
end;

procedure TTestStore.TestDeleteUsedPurchase;
var
  P: TPurchase;
  S: TSale;
  Picks: TLotPicks;
  BuyID, SellID: Int64;
begin
  ImportBitcoin;
  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'bitcoin';
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 5000000000000;
  FApp.SaveBuy(P, BuyID);

  S := Default(TSale);
  S.PortfolioID := FApp.DefaultPortfolioID;
  S.CoinID := 'bitcoin';
  S.OccurredOn := '2024-02-01 00:00';
  S.CurID := 'usd';
  S.BaseCurID := 'usd';
  S.Rate := OneRate;
  S.Qty := 50000000;
  S.Price := 6000000000000;
  SetLength(Picks, 1);
  Picks[0].PurchaseID := BuyID;
  Picks[0].Qty := 50000000;
  FApp.SaveSell(S, Picks, SellID);

  try
    FApp.DeleteOp(okBuy, BuyID);
    Fail('удаление списанной партии должно падать');
  except
    on E: EAppError do
      AssertTrue('текст о списании', Pos('списан', E.Message) > 0);
  end;
end;

procedure TTestStore.TestImportCoinsKeepsUsed;
var
  Coins: TCoinRefs;
  List: TCoinRefs;
  P: TPurchase;
  BuyID: Int64;
  I: Integer;
  HasA, HasB, HasC, HasD: Boolean;
begin
  SetLength(Coins, 3);
  Coins[0].ID := 'coin-a';
  Coins[0].Symbol := 'a';
  Coins[0].Name := 'Alpha';
  Coins[0].IconURL := 'http://a';
  Coins[0].MarketCap := 100000000;
  Coins[1].ID := 'coin-b';
  Coins[1].Symbol := 'b';
  Coins[1].Name := 'Beta';
  Coins[1].IconURL := 'http://b';
  Coins[1].MarketCap := 100000000;
  Coins[2].ID := 'coin-d';
  Coins[2].Symbol := 'd';
  Coins[2].Name := 'Delta';
  Coins[2].IconURL := 'http://d';
  Coins[2].MarketCap := 100000000;
  AssertEquals('загружены три монеты', 3, FApp.ImportCoins(Coins));
  AssertEquals('загружен начальный топ', 3, Length(FApp.ListCoins));

  P := Default(TPurchase);
  P.PortfolioID := FApp.DefaultPortfolioID;
  P.CoinID := 'coin-a';
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := 100000000;
  P.Price := 100000000;
  FApp.SaveBuy(P, BuyID);

  SetLength(Coins, 2);
  Coins[0].ID := 'coin-b';
  Coins[0].Symbol := 'b';
  Coins[0].Name := 'Beta';
  Coins[0].IconURL := 'http://b2';
  Coins[0].MarketCap := 200000000;
  Coins[1].ID := 'coin-c';
  Coins[1].Symbol := 'c';
  Coins[1].Name := 'Gamma';
  Coins[1].IconURL := 'http://c';
  Coins[1].MarketCap := 200000000;
  AssertEquals('в отборе три монеты с используемой', 3, FApp.ImportCoins(Coins));

  List := FApp.ListCoins;
  AssertEquals('устаревшая неиспользуемая удалена, используемая сохранена', 3, Length(List));
  HasA := False; HasB := False; HasC := False; HasD := False;
  for I := 0 to High(List) do
    if List[I].ID = 'coin-a' then HasA := True
    else if List[I].ID = 'coin-b' then HasB := True
    else if List[I].ID = 'coin-c' then HasC := True
    else if List[I].ID = 'coin-d' then HasD := True;
  AssertTrue('используемая coin-a сохранена', HasA);
  AssertTrue('coin-b из нового топа', HasB);
  AssertTrue('coin-c из нового топа', HasC);
  AssertFalse('coin-d удалена', HasD);
end;

initialization
  RegisterTest(TTestStore);
end.
