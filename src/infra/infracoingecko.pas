unit InfraCoinGecko;

{$mode objfpc}{$H+}{$codepage utf8}

{ Внешний API CoinGecko (spec/4-integrations.md). Без LCL.
  Ошибки сети/TLS не бросаются: возвращается False и текст AError. }

interface

uses
  Classes, SysUtils, CoreTypes;

{ GET /api/v3/coins/markets — страницы по 250 монет по убыванию капитализации,
  пока капитализация на странице не ниже AMinMarketCap (USD целиком). Монеты
  ниже порога не загружаются. Возвращает False + AError при сбое. }
function CoinGeckoFetchCoins(AMinMarketCap: Int64; out ACoins: TCoinRefs;
  out AError: string): Boolean;

{ Разбор одной страницы /coins/markets: в ACoins добавляются монеты с
  капитализацией не ниже AMinMarketCap; монета без капитализации пропускается.
  AStop — встретилась монета с капитализацией ниже порога. }
function ParseMarketsPage(const ARaw: string; AMinMarketCap: Int64;
  var ACoins: TCoinRefs; out APageCount: Integer; out AStop: Boolean;
  out AError: string): Boolean;

{ Проверяет, что в загруженном каталоге есть хотя бы одна монета с тикером и
  капитализацией не ниже AMinMarketCap (spec/4-integrations.md §4.2.1). }
function ValidateLoadedCoins(const ACoins: TCoinRefs; AMinMarketCap: Int64;
  out AError: string): Boolean;

{ GET /api/v3/simple/price?ids=..&vs_currencies=.. — цена одной монеты в валюте,
  Int64 1e8. Возвращает False, если пары нет или запрос не удался. }
function CoinGeckoFetchPrice(const ACoinID, ACurID: string;
  out APrice: Int64; out AError: string): Boolean;

{ Разбор ответа /simple/price для набора монет в usd: возвращает котировку
  для каждой запрошенной монеты, которая есть в ответе с положительной ценой.
  Монета без цены пропускается; некорректный JSON или форма ответа — ошибка. }
function ParseSimplePrices(const ARaw: string; const ACoinIDs: TQuoteCoinIDs;
  out AQuotes: TQuotes; out AError: string): Boolean;

{ GET /api/v3/simple/price?ids=..&vs_currencies=usd одним запросом на набор
  монет. Возвращает False + AError при сбое сети или неподходящем ответе. }
function CoinGeckoFetchQuotes(const ACoinIDs: TQuoteCoinIDs;
  out AQuotes: TQuotes; out AError: string): Boolean;

implementation

uses
  fphttpclient, opensslsockets, fpjson, jsonparser;

const
  BaseURL = 'https://api.coingecko.com/api/v3';
  MarketsURL = BaseURL + '/coins/markets?vs_currency=usd&order=market_cap_desc'
    + '&per_page=%d&page=%d&sparkline=false';
  CoinPageSize = 250;

resourcestring
  rsUnexpectedCoins = 'Неожиданный ответ /coins/markets';
  rsUnexpectedPrice = 'Неожиданный ответ /simple/price';
  rsNoSuitableCoins = 'В ответе нет ни одной монеты с тикером и капитализацией не ниже порога';

function GetURL(const AURL: string; out AError: string): string;
var
  H: TFPHTTPClient;
begin
  Result := '';
  AError := '';
  H := TFPHTTPClient.Create(nil);
  try
    H.AllowRedirect := True;
    H.ConnectTimeout := 5000;
    H.IOTimeout := 10000;
    H.AddHeader('User-Agent', 'mycoins/0.1');
    try
      Result := H.Get(AURL);
    except
      on E: Exception do
        AError := E.Message;
    end;
  finally
    H.Free;
  end;
end;

function ParseMarketsPage(const ARaw: string; AMinMarketCap: Int64;
  var ACoins: TCoinRefs; out APageCount: Integer; out AStop: Boolean;
  out AError: string): Boolean;
var
  J: TJSONData;
  Arr: TJSONArray;
  I, Base, Added: Integer;
  Item: TJSONObject;
  C: TCoinRef;
  MCData: TJSONData;
begin
  Result := False;
  AError := '';
  AStop := False;
  APageCount := 0;
  try
    J := GetJSON(ARaw);
    try
      if not (J is TJSONArray) or (TJSONArray(J).Count = 0) then
      begin
        AError := rsUnexpectedCoins;
        Exit;
      end;
      Arr := TJSONArray(J);
      APageCount := Arr.Count;
      Base := Length(ACoins);
      SetLength(ACoins, Base + Arr.Count);
      Added := 0;
      for I := 0 to Arr.Count - 1 do
      begin
        if not (Arr.Items[I] is TJSONObject) then
        begin
          AError := rsUnexpectedCoins;
          Exit;
        end;
        Item := Arr.Items[I] as TJSONObject;
        C.ID := LowerCase(Trim(Item.Get('id', '')));
        if C.ID = '' then
        begin
          AError := rsUnexpectedCoins;
          Exit;
        end;
        C.Symbol := LowerCase(Trim(Item.Get('symbol', '')));
        C.Name := Item.Get('name', '');
        C.IconURL := Item.Get('image', '');
        MCData := Item.Elements['market_cap'];
        if (MCData = nil) or MCData.IsNull then
          C.MarketCap := 0
        else
          C.MarketCap := Round(MCData.AsFloat);
        if C.MarketCap <= 0 then
          Continue;
        if C.MarketCap < AMinMarketCap then
        begin
          AStop := True;
          Break;
        end;
        ACoins[Base + Added] := C;
        Inc(Added);
      end;
      SetLength(ACoins, Base + Added);
      Result := True;
    finally
      J.Free;
    end;
  except
    on E: Exception do
      AError := E.Message;
  end;
end;

function CoinGeckoFetchCoins(AMinMarketCap: Int64; out ACoins: TCoinRefs;
  out AError: string): Boolean;
var
  Raw, Err: string;
  Page, PageCount: Integer;
  Stop: Boolean;
begin
  Result := False;
  ACoins := nil;
  AError := '';
  Page := 1;
  Stop := False;
  while not Stop do
  begin
    Raw := GetURL(Format(MarketsURL, [CoinPageSize, Page]), Err);
    if Err <> '' then
    begin
      ACoins := nil;
      AError := Err;
      Exit;
    end;
    if not ParseMarketsPage(Raw, AMinMarketCap, ACoins, PageCount, Stop, Err) then
    begin
      ACoins := nil;
      AError := Err;
      Exit;
    end;
    if PageCount < CoinPageSize then
      Stop := True;
    Inc(Page);
  end;
  if not ValidateLoadedCoins(ACoins, AMinMarketCap, Err) then
  begin
    ACoins := nil;
    AError := Err;
    Exit;
  end;
  Result := True;
end;

function ValidateLoadedCoins(const ACoins: TCoinRefs; AMinMarketCap: Int64;
  out AError: string): Boolean;
var
  I: Integer;
begin
  AError := '';
  for I := 0 to High(ACoins) do
    if (Trim(ACoins[I].Symbol) <> '') and (ACoins[I].MarketCap >= AMinMarketCap) then
      Exit(True);
  AError := rsNoSuitableCoins;
  Result := False;
end;

function CoinGeckoFetchPrice(const ACoinID, ACurID: string;
  out APrice: Int64; out AError: string): Boolean;
var
  Raw, Err: string;
  J: TJSONData;
  CoinObj: TJSONObject;
begin
  Result := False;
  APrice := 0;
  AError := '';
  Raw := GetURL(BaseURL + '/simple/price?ids=' + ACoinID
    + '&vs_currencies=' + ACurID, Err);
  if Err <> '' then
  begin
    AError := Err;
    Exit;
  end;
  try
    J := GetJSON(Raw);
    try
      if not (J is TJSONObject) then
      begin
        AError := rsUnexpectedPrice;
        Exit;
      end;
      CoinObj := TJSONObject(J).Objects[ACoinID];
      if CoinObj = nil then
        Exit;  // монеты нет в ответе — не ошибка, просто нет котировки
      if not (CoinObj.Elements[ACurID] is TJSONData) then
        Exit;
      if CoinObj.Elements[ACurID].IsNull then
        Exit;
      APrice := Round(CoinObj.Elements[ACurID].AsFloat * ScalePrice);
      if APrice <= 0 then
      begin
        APrice := 0;
        Exit;
      end;
      Result := True;
    finally
      J.Free;
    end;
  except
    on E: Exception do
      AError := E.Message;
  end;
end;

function ParseSimplePrices(const ARaw: string; const ACoinIDs: TQuoteCoinIDs;
  out AQuotes: TQuotes; out AError: string): Boolean;
var
  J, Data, Val: TJSONData;
  Obj, CoinObj: TJSONObject;
  I, JIdx: Integer;
  Price: Int64;
  Q: TQuote;
  Duplicate: Boolean;
begin
  Result := False;
  AQuotes := nil;
  AError := '';
  if Trim(ARaw) = '' then
  begin
    AError := rsUnexpectedPrice;
    Exit;
  end;
  try
    J := GetJSON(ARaw);
    try
      if not (J is TJSONObject) then
      begin
        AError := rsUnexpectedPrice;
        Exit;
      end;
      Obj := TJSONObject(J);
      for I := 0 to High(ACoinIDs) do
      begin
        Data := Obj.Find(ACoinIDs[I]);
        if Data = nil then
          Continue;
        if not (Data is TJSONObject) then
        begin
          AQuotes := nil;
          AError := rsUnexpectedPrice;
          Exit;
        end;
        CoinObj := TJSONObject(Data);
        Val := CoinObj.Find(DefaultBaseCur);
        if (Val = nil) or Val.IsNull then
          Continue;
        if Val.JSONType <> jtNumber then
        begin
          AQuotes := nil;
          AError := rsUnexpectedPrice;
          Exit;
        end;
        Price := Round(Val.AsFloat * ScalePrice);
        if Price <= 0 then
          Continue;
        Duplicate := False;
        for JIdx := 0 to High(AQuotes) do
          if AQuotes[JIdx].CoinID = ACoinIDs[I] then
          begin
            Duplicate := True;
            Break;
          end;
        if Duplicate then
          Continue;
        Q.CoinID := ACoinIDs[I];
        Q.CurID := DefaultBaseCur;
        Q.Price := Price;
        Q.FetchedAt := '';
        SetLength(AQuotes, Length(AQuotes) + 1);
        AQuotes[High(AQuotes)] := Q;
      end;
      Result := True;
    finally
      J.Free;
    end;
  except
    on E: Exception do
    begin
      AQuotes := nil;
      AError := E.Message;
    end;
  end;
end;

function CoinGeckoFetchQuotes(const ACoinIDs: TQuoteCoinIDs;
  out AQuotes: TQuotes; out AError: string): Boolean;
var
  Raw, Err, IDs: string;
  I: Integer;
begin
  Result := False;
  AQuotes := nil;
  AError := '';
  if Length(ACoinIDs) = 0 then
    Exit(True);
  IDs := '';
  for I := 0 to High(ACoinIDs) do
  begin
    if IDs <> '' then
      IDs := IDs + ',';
    IDs := IDs + ACoinIDs[I];
  end;
  Raw := GetURL(BaseURL + '/simple/price?ids=' + IDs
    + '&vs_currencies=' + DefaultBaseCur, Err);
  if Err <> '' then
  begin
    AError := Err;
    Exit;
  end;
  Result := ParseSimplePrices(Raw, ACoinIDs, AQuotes, AError);
end;

end.
