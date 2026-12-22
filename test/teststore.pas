unit TestStore;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, CoreTypes, CoreApp;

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
  FApp.ImportCoins(Coins);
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
  Coins[1].ID := 'coin-b';
  Coins[1].Symbol := 'b';
  Coins[1].Name := 'Beta';
  Coins[1].IconURL := 'http://b';
  Coins[2].ID := 'coin-d';
  Coins[2].Symbol := 'd';
  Coins[2].Name := 'Delta';
  Coins[2].IconURL := 'http://d';
  FApp.ImportCoins(Coins);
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
  Coins[1].ID := 'coin-c';
  Coins[1].Symbol := 'c';
  Coins[1].Name := 'Gamma';
  Coins[1].IconURL := 'http://c';
  FApp.ImportCoins(Coins);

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
