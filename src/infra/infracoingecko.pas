unit InfraCoinGecko;

{$mode objfpc}{$H+}{$codepage utf8}

{ Внешний API CoinGecko (spec/MODEL.md, раздел «Котировки»). Без LCL.
  Ошибки сети/TLS не бросаются: возвращается False и текст AError. }

interface

uses
  Classes, SysUtils, CoreTypes;

{ GET /api/v3/coins/markets?vs_currency=usd&order=market_cap_desc&per_page=100&page=1 —
  топ-100 монет по капитализации CoinGecko. Возвращает False + AError при сбое. }
function CoinGeckoFetchCoins(out ACoins: TCoinRefs; out AError: string): Boolean;

{ GET /api/v3/simple/price?ids=..&vs_currencies=.. — цена одной монеты в валюте,
  Int64 1e8. Возвращает False, если пары нет или запрос не удался. }
function CoinGeckoFetchPrice(const ACoinID, ACurID: string;
  out APrice: Int64; out AError: string): Boolean;

implementation

uses
  fphttpclient, opensslsockets, fpjson, jsonparser;

const
  BaseURL = 'https://api.coingecko.com/api/v3';
  TopCoinsURL = BaseURL + '/coins/markets?vs_currency=usd&order=market_cap_desc'
    + '&per_page=100&page=1&sparkline=false';

resourcestring
  rsUnexpectedCoins = 'Неожиданный ответ /coins/markets';
  rsUnexpectedPrice = 'Неожиданный ответ /simple/price';

function GetURL(const AURL: string; out AError: string): string;
var
  H: TFPHTTPClient;
begin
  Result := '';
  AError := '';
  H := TFPHTTPClient.Create(nil);
  try
    H.AllowRedirect := True;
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

function CoinGeckoFetchCoins(out ACoins: TCoinRefs; out AError: string): Boolean;
var
  Raw, Err: string;
  J: TJSONData;
  Arr: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  C: TCoinRef;
begin
  Result := False;
  ACoins := nil;
  Raw := GetURL(TopCoinsURL, Err);
  if Err <> '' then
  begin
    AError := Err;
    Exit;
  end;
  try
    J := GetJSON(Raw);
    try
      if not (J is TJSONArray) or (TJSONArray(J).Count = 0) then
      begin
        AError := rsUnexpectedCoins;
        Exit;
      end;
      Arr := TJSONArray(J);
      SetLength(ACoins, Arr.Count);
      for I := 0 to Arr.Count - 1 do
      begin
        Item := Arr.Items[I] as TJSONObject;
        C.ID := Item.Get('id', '');
        C.Symbol := Item.Get('symbol', '');
        C.Name := Item.Get('name', '');
        C.IconURL := Item.Get('image', '');
        ACoins[I] := C;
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

function CoinGeckoFetchPrice(const ACoinID, ACurID: string;
  out APrice: Int64; out AError: string): Boolean;
var
  Raw, Err: string;
  J: TJSONData;
  CoinObj: TJSONObject;
begin
  Result := False;
  APrice := 0;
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
      APrice := Round(CoinObj.Elements[ACurID].AsFloat * ScalePrice);
      Result := True;
    finally
      J.Free;
    end;
  except
    on E: Exception do
      AError := E.Message;
  end;
end;

end.
