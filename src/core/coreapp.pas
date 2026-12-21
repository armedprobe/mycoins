unit CoreApp;

{$mode objfpc}{$H+}{$codepage utf8}

{ Фасад приложения: координация хранилища (CoreStore), расчёта (CoreCalc) и
  валидации инвариантов модели (spec/2-model.md). Без LCL. }

interface

uses
  Classes, SysUtils, CoreTypes, CoreStore, CoreCalc;

type
  TCoreApp = class
  private
    FStore: TStore;
    function FilterPurchases(APortfolioID: Int64; const ASrc: TPurchases): TPurchases;
    function FilterSales(APortfolioID: Int64; const ASrc: TSales): TSales;
    procedure ValidatePurchase(const P: TPurchase; AIsEdit: Boolean);
    procedure ValidateSale(const S: TSale; const APicks: TLotPicks);
    function ParseInt64(const S: string; ADefault: Int64): Int64;
    function ParseDouble(const S: string; ADefault: Double): Double;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Open(const APath: string);
    procedure Close;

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
    function GetPortfolioID: Int64;   // 0 = «Все»
    procedure SetPortfolioID(AID: Int64);
    function GetSmallBalanceThreshold: Double;
    procedure SetSmallBalanceThreshold(AValue: Double);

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
    procedure EnsureCoin(const ACoinID: string);
    procedure ImportCoins(const ACoins: TCoinRefs);
  end;

implementation

resourcestring
  rsQtyMustBePositive = 'Количество покупки должно быть больше нуля';
  rsPriceNotNegative = 'Цена не может быть отрицательной';
  rsRateMustBePositive = 'Курс должен быть больше нуля';
  rsFeeNotNegative = 'Комиссия не может быть отрицательной';
  rsDateRequired = 'Не указана дата операции';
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

{ TCoreApp }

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

constructor TCoreApp.Create;
begin
  inherited Create;
  FStore := TStore.Create;
end;

destructor TCoreApp.Destroy;
begin
  FStore.Free;
  inherited Destroy;
end;

procedure TCoreApp.Open(const APath: string);
begin
  FStore.Open(APath);
end;

procedure TCoreApp.Close;
begin
  FStore.Close;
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
  Result := FStore.GetSetting(SettingVsCurrency, DefaultVsCurrency);
end;

procedure TCoreApp.SetVsCurrency(const ACurID: string);
begin
  FStore.SetSetting(SettingVsCurrency, ACurID);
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

procedure TCoreApp.ValidatePurchase(const P: TPurchase; AIsEdit: Boolean);
var
  Used: Int64;
begin
  if P.Qty <= 0 then
    raise EAppError.Create(rsQtyMustBePositive);
  if P.Price < 0 then
    raise EAppError.Create(rsPriceNotNegative);
  if P.Rate <= 0 then
    raise EAppError.Create(rsRateMustBePositive);
  if P.Fee < 0 then
    raise EAppError.Create(rsFeeNotNegative);
  if Trim(P.OccurredOn) = '' then
    raise EAppError.Create(rsDateRequired);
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
begin
  if S.Qty <= 0 then
    raise EAppError.Create(rsSaleQtyMustBePositive);
  if Trim(S.OccurredOn) = '' then
    raise EAppError.Create(rsDateRequired);
  if Length(APicks) = 0 then
    raise EAppError.Create(rsNoLotsSelected);

  SumQty := 0;
  for I := 0 to High(APicks) do
  begin
    if APicks[I].Qty <= 0 then
      raise EAppError.Create(rsDeductMustBePositive);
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
  Dummy: TSale;
  IsEdit: Boolean;
begin
  ValidateSale(S, APicks);
  SetLength(Usages, Length(APicks));
  for I := 0 to High(APicks) do
  begin
    Usages[I].SaleID := S.ID;
    Usages[I].PurchaseID := APicks[I].PurchaseID;
    Usages[I].Qty := APicks[I].Qty;
  end;

  IsEdit := (S.ID <> 0) and FStore.GetSale(S.ID, Dummy);
  if IsEdit then
  begin
    FStore.UpdateSale(S);
    FStore.ReplaceUsages(S.ID, Usages);
    AID := S.ID;
  end
  else
  begin
    AID := FStore.InsertSale(S);
    for I := 0 to High(Usages) do
      Usages[I].SaleID := AID;
    FStore.ReplaceUsages(AID, Usages);
  end;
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
  I: Integer;
  P: TPurchase;
  Avail: Int64;
  Opt: TLotOption;
begin
  Result := nil;
  Purchases := FStore.ListPurchases;
  for I := 0 to High(Purchases) do
  begin
    P := Purchases[I];
    if (P.CoinID <> ACoinID) or (P.BaseCurID <> ABaseCurID) then
      Continue;
    if (APortfolioID <> 0) and (P.PortfolioID <> APortfolioID) then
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
  Q.FetchedAt := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now);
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
  R.FetchedAt := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', Now);
  FStore.SaveFxRate(R);
end;

procedure TCoreApp.EnsureCoin(const ACoinID: string);
var
  C: TCoinRef;
begin
  if FStore.FindCoin(ACoinID, C) then
    Exit;
  C.ID := ACoinID;
  C.Symbol := '';
  C.Name := ACoinID;
  C.IconURL := '';
  FStore.UpsertCoin(C);
end;

procedure TCoreApp.ImportCoins(const ACoins: TCoinRefs);
begin
  FStore.ImportCoins(ACoins);
end;

end.
