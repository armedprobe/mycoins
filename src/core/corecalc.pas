unit CoreCalc;

{$mode objfpc}{$H+}{$codepage utf8}

{ Чистый расчёт P&L и агрегация позиций (spec/2-model.md, раздел «Расчёты»).
  Без LCL и без БД: вход — массивы записей, выход — производные структуры. }

interface

uses
  SysUtils, CoreTypes;

{ Себестоимость партии (покупки) в базовой валюте.
  qty*price*rate/1e8 + fee*rate/1e4 (всё в Double). }
function LotCost(const P: TPurchase): Double;

{ Выручка продажи в базовой валюте: qty*price*rate/1e8 − fee*rate/1e4. }
function SaleRevenue(const S: TSale): Double;

{ Списание себестоимости с партии: cost * used/qty, при полном списании — cost целиком. }
function DeductedCost(const P: TPurchase; AUsed: Int64): Double;

{ Сколько партии уже списано другими продажами (по всем usages). }
function UsedQty(const AUsages: TLotUsages; APurchaseID: Int64): Int64;

{ Сумма списаний по продаже в базовой валюте. }
function SaleDeduction(const S: TSale; const AUsages: TLotUsages;
  const APurchases: TPurchases): Double;

{ P&L продажи: выручка − сумма списаний по её usages. }
function SalePnl(const S: TSale; const AUsages: TLotUsages;
  const APurchases: TPurchases): Double;

{ Поиск котировки. Возвращает False, если пары нет. }
function FindQuote(const AQuotes: TQuotes; const ACoinID, ACurID: string;
  out APrice: Int64): Boolean;

{ Агрегация позиций. Ключ группы — coin_id: базовая валюта отсечена фильтром
  ABaseCurID (записи с другой базовой валютой пропускаются). Фильтр по портфелю
  выполняет вызывающий (CoreApp), передавая только нужные покупки/продажи.
  Ops внутри позиции — по occurred_on. Котировки берутся из AQuotes по
  (coin_id, base_cur_id). Символ/имя/иконка монеты — из ACoins (coinref). }
procedure BuildPositions(
  const APurchases: TPurchases;
  const ASales: TSales;
  const AUsages: TLotUsages;
  const APortfolios: TPortfolios;
  const ACoins: TCoinRefs;
  const AQuotes: TQuotes;
  const ABaseCurID: string;
  out APositions: TPositionRows);

implementation

resourcestring
  rsLotNotFound = 'Партия #%d не найдена';

function LotCost(const P: TPurchase): Double;
begin
  Result := ((P.Qty / ScaleQty) * (P.Price / ScalePrice) + P.Fee / ScaleFee)
    * (P.Rate / ScaleRate);
end;

function SaleRevenue(const S: TSale): Double;
begin
  Result := ((S.Qty / ScaleQty) * (S.Price / ScalePrice) - S.Fee / ScaleFee)
    * (S.Rate / ScaleRate);
end;

function DeductedCost(const P: TPurchase; AUsed: Int64): Double;
var
  C: Double;
begin
  C := LotCost(P);
  if AUsed >= P.Qty then
    Result := C
  else
    Result := C * (AUsed / P.Qty);
end;

function UsedQty(const AUsages: TLotUsages; APurchaseID: Int64): Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(AUsages) do
    if AUsages[I].PurchaseID = APurchaseID then
      Inc(Result, AUsages[I].Qty);
end;

function FindPurchase(const APurchases: TPurchases; AID: Int64): TPurchase;
var
  I: Integer;
begin
  for I := 0 to High(APurchases) do
    if APurchases[I].ID = AID then
      Exit(APurchases[I]);
  raise EAppError.CreateFmt(rsLotNotFound, [AID]);
end;

function SaleDeduction(const S: TSale; const AUsages: TLotUsages;
  const APurchases: TPurchases): Double;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(AUsages) do
    if AUsages[I].SaleID = S.ID then
      Result := Result + DeductedCost(FindPurchase(APurchases, AUsages[I].PurchaseID),
        AUsages[I].Qty);
end;

function SalePnl(const S: TSale; const AUsages: TLotUsages;
  const APurchases: TPurchases): Double;
begin
  Result := SaleRevenue(S) - SaleDeduction(S, AUsages, APurchases);
end;

function FindQuote(const AQuotes: TQuotes; const ACoinID, ACurID: string;
  out APrice: Int64): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(AQuotes) do
    if (AQuotes[I].CoinID = ACoinID) and (AQuotes[I].CurID = ACurID) then
    begin
      APrice := AQuotes[I].Price;
      Exit(True);
    end;
  Result := False;
end;

function PortfolioName(const APortfolios: TPortfolios; AID: Int64): string;
var
  I: Integer;
begin
  for I := 0 to High(APortfolios) do
    if APortfolios[I].ID = AID then
      Exit(APortfolios[I].Name);
  Result := '';
end;

function CoinSymbol(const ACoins: TCoinRefs; const ACoinID: string): TCoinRef;
var
  I: Integer;
begin
  for I := 0 to High(ACoins) do
    if ACoins[I].ID = ACoinID then
      Exit(ACoins[I]);
  Result.ID := ACoinID;
  Result.Symbol := '';
  Result.Name := ACoinID;
  Result.IconURL := '';
end;

procedure SortOps(var AOps: TOpRows);
var
  I, J: Integer;
  Tmp: TOpRow;

  function Before(const A, B: TOpRow): Boolean;
  begin
    if A.OccurredOn <> B.OccurredOn then
      Result := A.OccurredOn < B.OccurredOn
    else if A.Kind <> B.Kind then
      Result := A.Kind < B.Kind
    else
      Result := A.ID < B.ID;
  end;

begin
  for I := 0 to High(AOps) do
    for J := I + 1 to High(AOps) do
      if Before(AOps[J], AOps[I]) then
      begin
        Tmp := AOps[I];
        AOps[I] := AOps[J];
        AOps[J] := Tmp;
      end;
end;

procedure BuildPositions(
  const APurchases: TPurchases;
  const ASales: TSales;
  const AUsages: TLotUsages;
  const APortfolios: TPortfolios;
  const ACoins: TCoinRefs;
  const AQuotes: TQuotes;
  const ABaseCurID: string;
  out APositions: TPositionRows);
var
  Keys: array of string;
  I, K: Integer;
  P: TPurchase;
  S: TSale;
  Op: TOpRow;
  Used: Int64;
  Quote: Int64;
  Key: string;

  function IndexOfKey(const AKey: string): Integer;
  var
    N: Integer;
  begin
    for N := 0 to High(Keys) do
      if Keys[N] = AKey then
        Exit(N);
    Result := -1;
  end;

  procedure NewPosition(const ACoinID: string; const C: TCoinRef);
  var
    Pos: TPositionRow;
  begin
    Pos.CoinID := ACoinID;
    Pos.Symbol := C.Symbol;
    Pos.Name := C.Name;
    Pos.IconURL := C.IconURL;
    Pos.Qty := 0;
    Pos.Cost := 0;
    Pos.AvgPrice := 0;
    Pos.HasQuote := False;
    Pos.Quote := 0;
    Pos.Value := 0;
    Pos.PnL := 0;
    Pos.Ops := nil;
    SetLength(APositions, Length(APositions) + 1);
    APositions[High(APositions)] := Pos;
    SetLength(Keys, Length(Keys) + 1);
    Keys[High(Keys)] := ACoinID;
  end;

begin
  APositions := nil;
  Keys := nil;

  for I := 0 to High(APurchases) do
  begin
    P := APurchases[I];
    if P.BaseCurID <> ABaseCurID then
      Continue;
    Key := P.CoinID;
    K := IndexOfKey(Key);
    if K < 0 then
    begin
      NewPosition(P.CoinID, CoinSymbol(ACoins, P.CoinID));
      K := High(APositions);
    end;

    Used := UsedQty(AUsages, P.ID);
    Inc(APositions[K].Qty, P.Qty - Used);
    APositions[K].Cost := APositions[K].Cost + LotCost(P) - DeductedCost(P, Used);

    Op.Kind := okBuy;
    Op.ID := P.ID;
    Op.OccurredOn := P.OccurredOn;
    Op.CoinID := P.CoinID;
    Op.PortfolioID := P.PortfolioID;
    Op.PortfolioName := PortfolioName(APortfolios, P.PortfolioID);
    Op.CurID := P.CurID;
    Op.BaseCurID := P.BaseCurID;
    Op.Note := P.Note;
    Op.Qty := P.Qty;
    Op.Price := P.Price;
    Op.Fee := P.Fee;
    Op.Rate := P.Rate;
    Op.Amount := (P.Qty / ScaleQty) * (P.Price / ScalePrice)
      * (P.Rate / ScaleRate);
    Op.PnL := 0;
    SetLength(APositions[K].Ops, Length(APositions[K].Ops) + 1);
    APositions[K].Ops[High(APositions[K].Ops)] := Op;
  end;

  for I := 0 to High(ASales) do
  begin
    S := ASales[I];
    if S.BaseCurID <> ABaseCurID then
      Continue;
    Key := S.CoinID;
    K := IndexOfKey(Key);
    if K < 0 then
    begin
      NewPosition(S.CoinID, CoinSymbol(ACoins, S.CoinID));
      K := High(APositions);
    end;

    Op.Kind := okSell;
    Op.ID := S.ID;
    Op.OccurredOn := S.OccurredOn;
    Op.CoinID := S.CoinID;
    Op.PortfolioID := S.PortfolioID;
    Op.PortfolioName := PortfolioName(APortfolios, S.PortfolioID);
    Op.CurID := S.CurID;
    Op.BaseCurID := S.BaseCurID;
    Op.Note := S.Note;
    Op.Qty := S.Qty;
    Op.Price := S.Price;
    Op.Fee := S.Fee;
    Op.Rate := S.Rate;
    Op.Amount := (S.Qty / ScaleQty) * (S.Price / ScalePrice)
      * (S.Rate / ScaleRate);
    Op.PnL := SalePnl(S, AUsages, APurchases);
    SetLength(APositions[K].Ops, Length(APositions[K].Ops) + 1);
    APositions[K].Ops[High(APositions[K].Ops)] := Op;
  end;

  for I := 0 to High(APositions) do
  begin
    SortOps(APositions[I].Ops);
    if APositions[I].Qty > 0 then
      APositions[I].AvgPrice := APositions[I].Cost / (APositions[I].Qty / ScaleQty);
    if FindQuote(AQuotes, APositions[I].CoinID, ABaseCurID, Quote) then
    begin
      APositions[I].HasQuote := True;
      APositions[I].Quote := Quote / ScalePrice;
      APositions[I].Value := (APositions[I].Qty / ScaleQty) * APositions[I].Quote;
      APositions[I].PnL := APositions[I].Value - APositions[I].Cost;
    end;
  end;
end;

end.
