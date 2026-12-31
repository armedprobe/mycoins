unit TestQuoteRefresh;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, DateUtils, Classes, SyncObjs,
  db, sqldb, sqlite3conn,
  CoreTypes, CoreApp, CoreStore, CoreQuoteRefresh;

type
  TTestQuoteRefresh = class(TTestCase)
  private
    FApp: TCoreApp;
    FDbPath: string;
    FRefresher: TQuoteRefresher;
    FResults: array of TQuoteRefreshResult;
    procedure ImportCoins;
    function AddBuy(const ACoinID: string; APortfolioID: Int64): Int64;
    procedure AddBuyAndSellAll(const ACoinID: string);
    procedure AddFakeQuote(const ACoinID: string; APrice: Int64);
    procedure CreateRefresher;
    procedure WaitIdle;
    procedure WaitFetchFinished(ACount: Integer);
    function ReadStoredQuote(const ACoinID: string; out APrice: Int64;
      out AFetchedAt: string): Boolean;
    procedure AssertUtcNow(const AFetchedAt: string);
    procedure QuoteDone(const AResult: TQuoteRefreshResult);
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestFullRefreshWritesAllUsedCoinsAndResult;
    procedure TestEmptyRefreshSkipsNetwork;
    procedure TestSingleCoinRefreshOnlyRequestsCoin;
    procedure TestSingleCoinWithoutDealsNotRequested;
    procedure TestMissingCoinKeepsPreviousQuote;
    procedure TestResponseWithoutRequestedCoinsIsError;
    procedure TestFetchErrorKeepsDatabase;
    procedure TestCancelDoesNotWriteAndClearsQueue;
    procedure TestDestroyDuringFetchReturnsImmediately;
    procedure TestDuplicateCoinCoveredByActiveFull;
    procedure TestCoinNotInActiveFullQueued;
    procedure TestFullRefreshQueuedBehindCoin;
    procedure TestRepeatedFullDoesNotStartSecondRequest;
    procedure TestQuoteStoragePersistsAndReplaces;
    procedure TestSaveQuotesAtomic;
  end;

implementation

var
  FetchCallCount: Integer;
  FetchFinishedCount: Integer;
  FetchRequests: array of TQuoteCoinIDs;
  FakeQuotes: TQuotes;
  FakeOk: Boolean;
  FakeError: string;
  FakeBlock: Boolean;
  FakeStarted: TEvent;
  FakeRelease: TEvent;

function FakeFetch(const ACoinIDs: TQuoteCoinIDs; out AQuotes: TQuotes;
  out AError: string): Boolean;
var
  I, J: Integer;
  Match: Boolean;
begin
  Inc(FetchCallCount);
  SetLength(FetchRequests, Length(FetchRequests) + 1);
  FetchRequests[High(FetchRequests)] := Copy(ACoinIDs, 0, Length(ACoinIDs));
  if FakeBlock then
  begin
    FakeStarted.SetEvent;
    FakeRelease.WaitFor(10000);
  end;
  AQuotes := nil;
  AError := '';
  if FakeOk then
  begin
    for I := 0 to High(FakeQuotes) do
    begin
      Match := False;
      for J := 0 to High(ACoinIDs) do
        if ACoinIDs[J] = FakeQuotes[I].CoinID then
          Match := True;
      if Match then
      begin
        SetLength(AQuotes, Length(AQuotes) + 1);
        AQuotes[High(AQuotes)] := FakeQuotes[I];
      end;
    end;
    Result := True;
  end
  else
  begin
    AError := FakeError;
    Result := False;
  end;
  Inc(FetchFinishedCount);
end;

procedure TTestQuoteRefresh.SetUp;
begin
  FetchCallCount := 0;
  FetchFinishedCount := 0;
  FetchRequests := nil;
  FakeQuotes := nil;
  FakeOk := True;
  FakeError := '';
  FakeBlock := False;
  FakeStarted := TEvent.Create(nil, True, False, '');
  FakeRelease := TEvent.Create(nil, True, False, '');
  FRefresher := nil;
  FResults := nil;
  FDbPath := GetTempDir + 'mycoins_quote_test_'
    + IntToStr(Random(1000000000)) + '.db';
  FApp := TCoreApp.Create;
  FApp.Open(FDbPath);
  ImportCoins;
end;

procedure TTestQuoteRefresh.TearDown;
begin
  if Assigned(FakeRelease) then
    FakeRelease.SetEvent;
  if Assigned(FRefresher) then
  begin
    FRefresher.Free;
    FRefresher := nil;
  end;
  if Assigned(FApp) then
  begin
    FApp.Close;
    FApp.Free;
    FApp := nil;
  end;
  if FileExists(FDbPath) then
    DeleteFile(FDbPath);
  FakeStarted.Free;
  FakeRelease.Free;
end;

procedure TTestQuoteRefresh.ImportCoins;
var
  Coins: TCoinRefs;
  I: Integer;
  IDs: array [0..3] of string = ('coin-a', 'coin-b', 'coin-c', 'coin-d');
  Syms: array [0..3] of string = ('a', 'b', 'c', 'd');
begin
  SetLength(Coins, 4);
  for I := 0 to 3 do
  begin
    Coins[I].ID := IDs[I];
    Coins[I].Symbol := Syms[I];
    Coins[I].Name := 'Coin ' + Syms[I];
    Coins[I].IconURL := '';
    Coins[I].MarketCap := 1000000000;
  end;
  AssertEquals('справочник загружен', 4, FApp.ImportCoins(Coins));
end;

function TTestQuoteRefresh.AddBuy(const ACoinID: string;
  APortfolioID: Int64): Int64;
var
  P: TPurchase;
begin
  P := Default(TPurchase);
  P.PortfolioID := APortfolioID;
  P.CoinID := ACoinID;
  P.OccurredOn := '2024-01-01 00:00';
  P.CurID := 'usd';
  P.BaseCurID := 'usd';
  P.Rate := OneRate;
  P.Qty := ScaleQty;
  P.Price := ScalePrice;
  FApp.SaveBuy(P, Result);
end;

procedure TTestQuoteRefresh.AddBuyAndSellAll(const ACoinID: string);
var
  BuyID: Int64;
  S: TSale;
  Picks: TLotPicks;
  SaleID: Int64;
begin
  BuyID := AddBuy(ACoinID, FApp.DefaultPortfolioID);
  S := Default(TSale);
  S.PortfolioID := FApp.DefaultPortfolioID;
  S.CoinID := ACoinID;
  S.OccurredOn := '2024-02-01 00:00';
  S.CurID := 'usd';
  S.BaseCurID := 'usd';
  S.Rate := OneRate;
  S.Qty := ScaleQty;
  S.Price := 2 * ScalePrice;
  SetLength(Picks, 1);
  Picks[0].PurchaseID := BuyID;
  Picks[0].Qty := ScaleQty;
  FApp.SaveSell(S, Picks, SaleID);
end;

procedure TTestQuoteRefresh.AddFakeQuote(const ACoinID: string;
  APrice: Int64);
begin
  SetLength(FakeQuotes, Length(FakeQuotes) + 1);
  FakeQuotes[High(FakeQuotes)].CoinID := ACoinID;
  FakeQuotes[High(FakeQuotes)].CurID := 'usd';
  FakeQuotes[High(FakeQuotes)].Price := APrice;
  FakeQuotes[High(FakeQuotes)].FetchedAt := '';
end;

procedure TTestQuoteRefresh.CreateRefresher;
begin
  FRefresher := TQuoteRefresher.Create(FDbPath, @FakeFetch);
  FRefresher.OnDone := @QuoteDone;
end;

procedure TTestQuoteRefresh.QuoteDone(const AResult: TQuoteRefreshResult);
begin
  SetLength(FResults, Length(FResults) + 1);
  FResults[High(FResults)] := AResult;
end;

procedure TTestQuoteRefresh.WaitIdle;
var
  I: Integer;
begin
  for I := 1 to 2500 do
  begin
    CheckSynchronize;
    if not FRefresher.IsBusy then
      Break;
    Sleep(2);
  end;
  CheckSynchronize;
  CheckSynchronize;
  AssertFalse('обновление завершено', FRefresher.IsBusy);
end;

procedure TTestQuoteRefresh.WaitFetchFinished(ACount: Integer);
var
  I: Integer;
begin
  for I := 1 to 2500 do
  begin
    CheckSynchronize;
    if FetchFinishedCount >= ACount then
      Break;
    Sleep(2);
  end;
  CheckSynchronize;
  AssertTrue('запрос завершился', FetchFinishedCount >= ACount);
end;

function TTestQuoteRefresh.ReadStoredQuote(const ACoinID: string;
  out APrice: Int64; out AFetchedAt: string): Boolean;
var
  Store: TStore;
  Q: TQuote;
begin
  Store := TStore.Create;
  try
    Store.Open(FDbPath);
    Result := Store.GetQuote(ACoinID, 'usd', Q);
    if Result then
    begin
      APrice := Q.Price;
      AFetchedAt := Q.FetchedAt;
    end;
  finally
    Store.Free;
  end;
end;

procedure TTestQuoteRefresh.AssertUtcNow(const AFetchedAt: string);
var
  Y, M, D, H, Mi, S: Integer;
  DatePart, TimePart, DT, NowUtc: TDateTime;
begin
  AssertEquals('время UTC ISO-8601', 20, Length(AFetchedAt));
  AssertEquals('разделитель даты и времени', 'T', Copy(AFetchedAt, 11, 1));
  AssertEquals('суффикс Z', 'Z', Copy(AFetchedAt, 20, 1));
  Y := StrToInt(Copy(AFetchedAt, 1, 4));
  M := StrToInt(Copy(AFetchedAt, 6, 2));
  D := StrToInt(Copy(AFetchedAt, 9, 2));
  H := StrToInt(Copy(AFetchedAt, 12, 2));
  Mi := StrToInt(Copy(AFetchedAt, 15, 2));
  S := StrToInt(Copy(AFetchedAt, 18, 2));
  AssertTrue('дата корректна', TryEncodeDate(Y, M, D, DatePart));
  AssertTrue('время корректно', TryEncodeTime(H, Mi, S, 0, TimePart));
  DT := DatePart + TimePart;
  NowUtc := LocalTimeToUniversal(Now);
  AssertTrue('время получено в UTC', Abs(DT - NowUtc) < 5 / (24 * 60));
end;

procedure TTestQuoteRefresh.TestFullRefreshWritesAllUsedCoinsAndResult;
var
  Store: TStore;
  PortID: Int64;
  P: TPurchase;
  I: Integer;
  Price: Int64;
  FetchedAt: string;
  HasA, HasB, HasC: Boolean;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  Store := TStore.Create;
  try
    Store.Open(FDbPath);
    PortID := Store.InsertPortfolio('Второй', '');
    P := Default(TPurchase);
    P.PortfolioID := PortID;
    P.CoinID := 'coin-b';
    P.OccurredOn := '2024-01-01 00:00';
    P.CurID := 'usd';
    P.BaseCurID := 'usd';
    P.Rate := OneRate;
    P.Qty := ScaleQty;
    P.Price := ScalePrice;
    Store.InsertPurchase(P);
  finally
    Store.Free;
  end;
  AddBuyAndSellAll('coin-c');

  AddFakeQuote('coin-a', 100 * ScalePrice);
  AddFakeQuote('coin-b', 200 * ScalePrice);
  AddFakeQuote('coin-c', 300 * ScalePrice);
  AddFakeQuote('coin-d', 400 * ScalePrice);
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  WaitIdle;

  AssertEquals('один сетевой запрос', 1, FetchCallCount);
  AssertEquals('одна запись запроса', 1, Length(FetchRequests));
  AssertEquals('запрошены три монеты со сделками', 3,
    Length(FetchRequests[0]));
  HasA := False;
  HasB := False;
  HasC := False;
  for I := 0 to High(FetchRequests[0]) do
    if FetchRequests[0][I] = 'coin-a' then HasA := True
    else if FetchRequests[0][I] = 'coin-b' then HasB := True
    else if FetchRequests[0][I] = 'coin-c' then HasC := True;
  AssertTrue('coin-a в запросе', HasA);
  AssertTrue('coin-b из другого портфеля в запросе', HasB);
  AssertTrue('полностью проданная coin-c в запросе', HasC);

  AssertEquals('один результат', 1, Length(FResults));
  AssertEquals('обновлено три монеты', 3, FResults[0].UpdatedCount);
  AssertEquals('отсутствующих нет', 0, Length(FResults[0].MissingCoins));
  AssertEquals('ошибки нет', '', FResults[0].ErrorText);

  AssertTrue('котировка coin-a сохранена',
    FApp.GetQuote('coin-a', 'usd', Price));
  AssertEquals('цена coin-a', 100 * ScalePrice, Price);
  AssertTrue('котировка coin-b сохранена',
    FApp.GetQuote('coin-b', 'usd', Price));
  AssertEquals('цена coin-b', 200 * ScalePrice, Price);
  AssertTrue('котировка coin-c сохранена',
    FApp.GetQuote('coin-c', 'usd', Price));
  AssertEquals('цена coin-c', 300 * ScalePrice, Price);
  AssertFalse('котировка coin-d не сохранена',
    FApp.GetQuote('coin-d', 'usd', Price));

  AssertTrue('время получения прочитано',
    ReadStoredQuote('coin-a', Price, FetchedAt));
  AssertUtcNow(FetchedAt);
end;

procedure TTestQuoteRefresh.TestEmptyRefreshSkipsNetwork;
var
  Store: TStore;
begin
  CreateRefresher;
  AssertTrue('полное обновление принято', FRefresher.RequestFull);
  WaitIdle;
  AssertEquals('сетевых запросов нет', 0, FetchCallCount);
  AssertEquals('результат получен', 1, Length(FResults));
  AssertEquals('ничего не обновлено', 0, FResults[0].UpdatedCount);
  AssertEquals('отсутствующих нет', 0, Length(FResults[0].MissingCoins));
  AssertEquals('ошибки нет', '', FResults[0].ErrorText);
  Store := TStore.Create;
  try
    Store.Open(FDbPath);
    AssertEquals('котировок в базе нет', 0, Length(Store.ListQuotes));
  finally
    Store.Free;
  end;
end;

procedure TTestQuoteRefresh.TestSingleCoinRefreshOnlyRequestsCoin;
var
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddBuy('coin-b', FApp.DefaultPortfolioID);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  AddFakeQuote('coin-b', 20 * ScalePrice);
  CreateRefresher;

  AssertTrue('обновление монеты принято',
    FRefresher.RequestCoin('coin-a'));
  WaitIdle;

  AssertEquals('один запрос', 1, FetchCallCount);
  AssertEquals('запрошена одна монета', 1, Length(FetchRequests[0]));
  AssertEquals('это coin-a', 'coin-a', FetchRequests[0][0]);
  AssertEquals('один результат', 1, Length(FResults));
  AssertEquals('обновлена одна монета', 1, FResults[0].UpdatedCount);
  AssertTrue('coin-a обновлена', FApp.GetQuote('coin-a', 'usd', Price));
  AssertEquals('цена coin-a', 10 * ScalePrice, Price);
  AssertFalse('coin-b не запрашивалась и не сохранена',
    FApp.GetQuote('coin-b', 'usd', Price));
end;

procedure TTestQuoteRefresh.TestSingleCoinWithoutDealsNotRequested;
begin
  CreateRefresher;
  AssertTrue('запрос монеты принят', FRefresher.RequestCoin('coin-d'));
  WaitIdle;
  AssertEquals('сетевых запросов нет', 0, FetchCallCount);
  AssertEquals('результат получен', 1, Length(FResults));
  AssertEquals('ничего не обновлено', 0, FResults[0].UpdatedCount);
  AssertEquals('ошибки нет', '', FResults[0].ErrorText);
end;

procedure TTestQuoteRefresh.TestMissingCoinKeepsPreviousQuote;
var
  Price: Int64;
  FetchedAt: string;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddBuy('coin-b', FApp.DefaultPortfolioID);
  FApp.SetQuote('coin-b', 'usd', 7 * ScalePrice);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  WaitIdle;

  AssertEquals('один запрос', 1, FetchCallCount);
  AssertEquals('результат получен', 1, Length(FResults));
  AssertEquals('обновлена одна монета', 1, FResults[0].UpdatedCount);
  AssertEquals('coin-b отсутствует в ответе', 1,
    Length(FResults[0].MissingCoins));
  AssertEquals('это coin-b', 'coin-b', FResults[0].MissingCoins[0]);
  AssertEquals('ошибки нет', '', FResults[0].ErrorText);

  AssertTrue('coin-a обновлена', FApp.GetQuote('coin-a', 'usd', Price));
  AssertEquals('цена coin-a', 10 * ScalePrice, Price);
  AssertTrue('coin-b сохранена', FApp.GetQuote('coin-b', 'usd', Price));
  AssertEquals('прежняя цена coin-b', 7 * ScalePrice, Price);
  AssertTrue('время coin-b прочитано',
    ReadStoredQuote('coin-b', Price, FetchedAt));
  AssertTrue('время coin-b не пустое', FetchedAt <> '');
end;

procedure TTestQuoteRefresh.TestFetchErrorKeepsDatabase;
var
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  FApp.SetQuote('coin-a', 'usd', 7 * ScalePrice);
  FakeOk := False;
  FakeError := 'сеть недоступна';
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  WaitIdle;

  AssertEquals('один запрос', 1, FetchCallCount);
  AssertEquals('результат получен', 1, Length(FResults));
  AssertEquals('текст ошибки', 'сеть недоступна', FResults[0].ErrorText);
  AssertEquals('ничего не обновлено', 0, FResults[0].UpdatedCount);
  AssertTrue('прежняя котировка сохранена',
    FApp.GetQuote('coin-a', 'usd', Price));
  AssertEquals('прежняя цена', 7 * ScalePrice, Price);
end;

procedure TTestQuoteRefresh.TestResponseWithoutRequestedCoinsIsError;
var
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  FApp.SetQuote('coin-a', 'usd', 7 * ScalePrice);
  FakeOk := True;
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  WaitIdle;

  AssertEquals('один запрос', 1, FetchCallCount);
  AssertEquals('результат получен', 1, Length(FResults));
  AssertTrue('ответ без запрошенных монет — ошибка',
    FResults[0].ErrorText <> '');
  AssertEquals('ничего не обновлено', 0, FResults[0].UpdatedCount);
  AssertEquals('coin-a отсутствует в ответе', 1,
    Length(FResults[0].MissingCoins));
  AssertTrue('прежняя котировка сохранена',
    FApp.GetQuote('coin-a', 'usd', Price));
  AssertEquals('прежняя цена', 7 * ScalePrice, Price);
end;

procedure TTestQuoteRefresh.TestCancelDoesNotWriteAndClearsQueue;
var
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  AddFakeQuote('coin-c', 30 * ScalePrice);
  FakeBlock := True;
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  AssertTrue('запрос начался',
    FakeStarted.WaitFor(5000) = wrSignaled);
  AssertTrue('идёт обновление', FRefresher.IsBusy);

  AddBuy('coin-c', FApp.DefaultPortfolioID);
  AssertTrue('монета вне активного запроса поставлена в очередь',
    FRefresher.RequestCoin('coin-c'));
  FRefresher.Cancel;
  AssertFalse('после отмены обновление не идёт', FRefresher.IsBusy);
  FakeRelease.SetEvent;
  WaitFetchFinished(1);
  WaitIdle;
  Sleep(20);
  CheckSynchronize;

  AssertEquals('выполнен только начатый запрос', 1, FetchCallCount);
  AssertEquals('результатов нет', 0, Length(FResults));
  AssertFalse('котировка coin-a не записана',
    FApp.GetQuote('coin-a', 'usd', Price));
  AssertFalse('котировка coin-c не записана',
    FApp.GetQuote('coin-c', 'usd', Price));
end;

procedure TTestQuoteRefresh.TestDestroyDuringFetchReturnsImmediately;
var
  Started: QWord;
  Elapsed: QWord;
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  FakeBlock := True;
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  AssertTrue('запрос начался',
    FakeStarted.WaitFor(5000) = wrSignaled);
  Started := TThread.GetTickCount64;
  FRefresher.Free;
  FRefresher := nil;
  Elapsed := TThread.GetTickCount64 - Started;
  AssertTrue('закрытие не ждёт сети', Elapsed < 1000);

  FakeRelease.SetEvent;
  WaitFetchFinished(1);
  Sleep(50);
  CheckSynchronize;
  AssertFalse('котировка не записана',
    FApp.GetQuote('coin-a', 'usd', Price));
  AssertEquals('результатов нет', 0, Length(FResults));
end;

procedure TTestQuoteRefresh.TestDuplicateCoinCoveredByActiveFull;
var
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddBuy('coin-b', FApp.DefaultPortfolioID);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  AddFakeQuote('coin-b', 20 * ScalePrice);
  FakeBlock := True;
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  AssertTrue('запрос начался',
    FakeStarted.WaitFor(5000) = wrSignaled);
  AssertTrue('монета покрыта текущим полным обновлением',
    FRefresher.RequestCoin('coin-a'));
  FakeRelease.SetEvent;
  WaitIdle;

  AssertEquals('отдельного запроса нет', 1, FetchCallCount);
  AssertEquals('одна запись запроса', 1, Length(FetchRequests));
  AssertEquals('результат один', 1, Length(FResults));
  AssertEquals('обновлены обе монеты', 2, FResults[0].UpdatedCount);
  AssertTrue('coin-a сохранена', FApp.GetQuote('coin-a', 'usd', Price));
  AssertTrue('coin-b сохранена', FApp.GetQuote('coin-b', 'usd', Price));
end;

procedure TTestQuoteRefresh.TestCoinNotInActiveFullQueued;
var
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  AddFakeQuote('coin-c', 30 * ScalePrice);
  FakeBlock := True;
  CreateRefresher;

  AssertTrue('полное обновление запущено', FRefresher.RequestFull);
  AssertTrue('запрос начался',
    FakeStarted.WaitFor(5000) = wrSignaled);

  AddBuy('coin-c', FApp.DefaultPortfolioID);
  AssertTrue('монета вне активного запроса поставлена в очередь',
    FRefresher.RequestCoin('coin-c'));
  FakeRelease.SetEvent;
  WaitIdle;

  AssertEquals('два запроса', 2, FetchCallCount);
  AssertEquals('первый запрос — coin-a', 'coin-a', FetchRequests[0][0]);
  AssertEquals('второй запрос — coin-c', 1, Length(FetchRequests[1]));
  AssertEquals('это coin-c', 'coin-c', FetchRequests[1][0]);
  AssertEquals('два результата', 2, Length(FResults));
  AssertTrue('coin-a сохранена', FApp.GetQuote('coin-a', 'usd', Price));
  AssertTrue('coin-c сохранена', FApp.GetQuote('coin-c', 'usd', Price));
end;

procedure TTestQuoteRefresh.TestRepeatedFullDoesNotStartSecondRequest;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  FakeBlock := True;
  CreateRefresher;

  AssertTrue('первое полное обновление запущено', FRefresher.RequestFull);
  AssertTrue('запрос начался',
    FakeStarted.WaitFor(5000) = wrSignaled);
  AssertFalse('повторная команда не запускает запрос',
    FRefresher.RequestFull);
  AssertFalse('и ещё одна повторная команда тоже',
    FRefresher.RequestFull);
  FakeRelease.SetEvent;
  WaitIdle;

  AssertEquals('выполнен один запрос', 1, FetchCallCount);
  AssertEquals('получен один результат', 1, Length(FResults));
end;

procedure TTestQuoteRefresh.TestFullRefreshQueuedBehindCoin;
var
  I: Integer;
  Price: Int64;
begin
  AddBuy('coin-a', FApp.DefaultPortfolioID);
  AddBuy('coin-b', FApp.DefaultPortfolioID);
  AddFakeQuote('coin-a', 10 * ScalePrice);
  AddFakeQuote('coin-b', 20 * ScalePrice);
  FakeBlock := True;
  CreateRefresher;

  AssertTrue('обновление монеты запущено',
    FRefresher.RequestCoin('coin-a'));
  AssertTrue('запрос начался',
    FakeStarted.WaitFor(5000) = wrSignaled);
  AssertTrue('полное обновление встало в очередь за монетой',
    FRefresher.RequestFull);
  AssertFalse('повторное полное обновление не ставится в очередь',
    FRefresher.RequestFull);
  FakeRelease.SetEvent;
  WaitIdle;

  AssertEquals('два запроса', 2, FetchCallCount);
  AssertEquals('первый запрос — одна монета', 1,
    Length(FetchRequests[0]));
  AssertEquals('это coin-a', 'coin-a', FetchRequests[0][0]);
  AssertEquals('второй запрос — все монеты со сделками', 2,
    Length(FetchRequests[1]));
  AssertEquals('два результата', 2, Length(FResults));
  AssertTrue('coin-a сохранена', FApp.GetQuote('coin-a', 'usd', Price));
  AssertTrue('coin-b сохранена', FApp.GetQuote('coin-b', 'usd', Price));
  for I := 0 to High(FetchRequests[1]) do
    AssertTrue('в полном запросе только используемые монеты',
      (FetchRequests[1][I] = 'coin-a') or (FetchRequests[1][I] = 'coin-b'));
end;

procedure TTestQuoteRefresh.TestQuoteStoragePersistsAndReplaces;
var
  Store: TStore;
  Q: TQuote;
  Qs: TQuotes;
begin
  Store := TStore.Create;
  try
    Store.Open(FDbPath);
    Q := Default(TQuote);
    Q.CoinID := 'coin-a';
    Q.CurID := 'usd';
    Q.Price := 12 * ScalePrice;
    Q.FetchedAt := '2024-01-02T03:04:05Z';
    SetLength(Qs, 1);
    Qs[0] := Q;
    Store.SaveQuotes(Qs);
  finally
    Store.Free;
  end;

  Store := TStore.Create;
  try
    Store.Open(FDbPath);
    AssertTrue('котировка видна после повторного открытия',
      Store.GetQuote('coin-a', 'usd', Q));
    AssertEquals('прежняя цена', 12 * ScalePrice, Q.Price);
    AssertEquals('время UTC ISO-8601', '2024-01-02T03:04:05Z',
      Q.FetchedAt);
    AssertEquals('одна котировка в базе', 1, Length(Store.ListQuotes));

    Q.Price := 15 * ScalePrice;
    Q.FetchedAt := '2024-01-03T03:04:05Z';
    SetLength(Qs, 1);
    Qs[0] := Q;
    Store.SaveQuotes(Qs);
    AssertTrue('котировка заменена',
      Store.GetQuote('coin-a', 'usd', Q));
    AssertEquals('новая цена', 15 * ScalePrice, Q.Price);
    AssertEquals('новое время', '2024-01-03T03:04:05Z', Q.FetchedAt);
    AssertEquals('история не ведётся', 1, Length(Store.ListQuotes));
  finally
    Store.Free;
  end;
end;

procedure TTestQuoteRefresh.TestSaveQuotesAtomic;
var
  Store: TStore;
  Conn: TSQLite3Connection;
  Tr: TSQLTransaction;
  Qs: TQuotes;
  Q: TQuote;
  Raised: Boolean;
begin
  Conn := TSQLite3Connection.Create(nil);
  Tr := TSQLTransaction.Create(nil);
  try
    Conn.DatabaseName := FDbPath;
    Conn.Transaction := Tr;
    Tr.DataBase := Conn;
    Conn.Open;
    Tr.StartTransaction;
    Conn.ExecuteDirect('CREATE TRIGGER fail_quote BEFORE INSERT ON quote'
      + ' WHEN NEW.coin_id = ''coin-b'''
      + ' BEGIN SELECT RAISE(ABORT, ''boom''); END');
    Tr.Commit;
  finally
    Tr.Free;
    Conn.Free;
  end;
  Store := TStore.Create;
  try
    Store.Open(FDbPath);
    SetLength(Qs, 2);
    Q := Default(TQuote);
    Q.CoinID := 'coin-a';
    Q.CurID := 'usd';
    Q.Price := 10 * ScalePrice;
    Q.FetchedAt := '2024-01-02T03:04:05Z';
    Qs[0] := Q;
    Q.CoinID := 'coin-b';
    Q.Price := 20 * ScalePrice;
    Qs[1] := Q;
    Raised := False;
    try
      Store.SaveQuotes(Qs);
    except
      on E: Exception do
        Raised := True;
    end;
    AssertTrue('ошибка записи второй котировки', Raised);
    AssertFalse('первая котировка не записана',
      Store.GetQuote('coin-a', 'usd', Q));
  finally
    Store.Free;
  end;
end;

initialization
  RegisterTest(TTestQuoteRefresh);
end.
