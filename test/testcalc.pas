unit TestCalc;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, CoreTypes, CoreCalc;

type
  TTestCalc = class(TTestCase)
  private
    procedure AssertClose(AExpected, AActual: Double; const AMsg: string);
  published
    procedure TestLotCost;
    procedure TestDeductedCostPartial;
    procedure TestDeductedCostFull;
    procedure TestSaleRevenue;
    procedure TestBuildPositions;
    procedure TestBuildPositionsZeroBalance;
  end;

implementation

function Buy(AQty, APrice: Int64): TPurchase;
begin
  Result := Default(TPurchase);
  Result.ID := 1;
  Result.PortfolioID := 1;
  Result.CoinID := 'bitcoin';
  Result.OccurredOn := '2024-01-01 00:00';
  Result.CurID := 'usd';
  Result.BaseCurID := 'usd';
  Result.Rate := OneRate;
  Result.Qty := AQty;
  Result.Price := APrice;
end;

procedure TTestCalc.AssertClose(AExpected, AActual: Double; const AMsg: string);
begin
  AssertEquals(AMsg, AExpected, AActual, 1e-6);
end;

procedure TTestCalc.TestLotCost;
var
  P: TPurchase;
begin
  P := Buy(100000000, 6000000000000); // 1 BTC @ 60000 usd, fee 0
  AssertClose(60000.0, LotCost(P), 'cost без комиссии');
  P.Fee := 1000000; // 100 usd (1e4)
  AssertClose(60100.0, LotCost(P), 'cost с комиссией 100 usd');
end;

procedure TTestCalc.TestDeductedCostPartial;
var
  P: TPurchase;
begin
  P := Buy(100000000, 5000000000000); // 1 BTC @ 50000
  AssertClose(25000.0, DeductedCost(P, 50000000), 'списание половины');
end;

procedure TTestCalc.TestDeductedCostFull;
var
  P: TPurchase;
begin
  P := Buy(100000000, 5000000000000);
  AssertClose(50000.0, DeductedCost(P, 100000000), 'списание целиком');
end;

procedure TTestCalc.TestSaleRevenue;
var
  S: TSale;
begin
  S := Default(TSale);
  S.Qty := 50000000;             // 0.5 BTC
  S.Price := 6000000000000;      // 60000 usd
  S.Rate := OneRate;
  S.CurID := 'usd';
  S.BaseCurID := 'usd';
  AssertClose(30000.0, SaleRevenue(S), 'выручка 0.5 BTC @ 60000');
end;

procedure TTestCalc.TestBuildPositions;
var
  P: TPurchases;
  S: TSales;
  U: TLotUsages;
  Ports: TPortfolios;
  Coins: TCoinRefs;
  Quotes: TQuotes;
  Pos: TPositionRows;
  Prt: TPortfolio;
  C: TCoinRef;
begin
  SetLength(P, 1);
  P[0] := Buy(100000000, 5000000000000); // 1 BTC @ 50000

  SetLength(S, 1);
  S[0] := Default(TSale);
  S[0].ID := 1;
  S[0].PortfolioID := 1;
  S[0].CoinID := 'bitcoin';
  S[0].OccurredOn := '2024-02-01 00:00';
  S[0].CurID := 'usd';
  S[0].BaseCurID := 'usd';
  S[0].Rate := OneRate;
  S[0].Qty := 50000000;          // 0.5 BTC
  S[0].Price := 6000000000000;   // 60000 usd

  SetLength(U, 1);
  U[0].SaleID := 1;
  U[0].PurchaseID := 1;
  U[0].Qty := 50000000;

  Prt.ID := 1;
  Prt.Name := 'Основной';
  SetLength(Ports, 1);
  Ports[0] := Prt;

  C.ID := 'bitcoin';
  C.Symbol := 'btc';
  C.Name := 'Bitcoin';
  SetLength(Coins, 1);
  Coins[0] := C;

  Quotes := nil;

  BuildPositions(P, S, U, Ports, Coins, Quotes, 'usd', Pos);

  AssertEquals('одна позиция', 1, Length(Pos));
  AssertEquals('остаток qty', Int64(50000000), Pos[0].Qty);
  AssertClose(25000.0, Pos[0].Cost, 'остаток себестоимости');
  AssertClose(50000.0, Pos[0].AvgPrice, 'цена входа остатка');
  AssertEquals('две операции', 2, Length(Pos[0].Ops));
  AssertClose(5000.0, Pos[0].Ops[1].PnL, 'P&L продажи');
end;

procedure TTestCalc.TestBuildPositionsZeroBalance;
var
  P: TPurchases;
  S: TSales;
  U: TLotUsages;
  Ports: TPortfolios;
  Coins: TCoinRefs;
  Quotes: TQuotes;
  Pos: TPositionRows;
  Prt: TPortfolio;
  C: TCoinRef;
begin
  SetLength(P, 1);
  P[0] := Buy(100000000, 5000000000000); // 1 BTC @ 50000

  SetLength(S, 1);
  S[0] := Default(TSale);
  S[0].ID := 1;
  S[0].PortfolioID := 1;
  S[0].CoinID := 'bitcoin';
  S[0].OccurredOn := '2024-02-01 00:00';
  S[0].CurID := 'usd';
  S[0].BaseCurID := 'usd';
  S[0].Rate := OneRate;
  S[0].Qty := 100000000;
  S[0].Price := 6000000000000;

  SetLength(U, 1);
  U[0].SaleID := 1;
  U[0].PurchaseID := 1;
  U[0].Qty := 100000000;

  Prt.ID := 1;
  Prt.Name := 'Основной';
  SetLength(Ports, 1);
  Ports[0] := Prt;

  C.ID := 'bitcoin';
  C.Symbol := 'btc';
  C.Name := 'Bitcoin';
  SetLength(Coins, 1);
  Coins[0] := C;

  Quotes := nil;

  BuildPositions(P, S, U, Ports, Coins, Quotes, 'usd', Pos);

  AssertEquals('остаток qty', Int64(0), Pos[0].Qty);
  AssertClose(0.0, Pos[0].Cost, 'себестоимость нулевого остатка');
  AssertClose(0.0, Pos[0].AvgPrice, 'цена входа нулевого остатка');
end;

initialization
  RegisterTest(TTestCalc);
end.
