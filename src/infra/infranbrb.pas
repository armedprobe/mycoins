unit InfraNbrb;

{$mode objfpc}{$H+}{$codepage utf8}

{ Внешний API НБРБ (spec/4-integrations.md). Без LCL.
  НБРБ отдаёт только X → BYN, поэтому BYN — пивот. }

interface

uses
  Classes, SysUtils, CoreTypes;

type
  TCurRate = record
    CurID: string;      // ISO-4217, нижний регистр
    RateToByn: Int64;   // 1e8: 1 cur_id = rate BYN
  end;
  TCurRates = array of TCurRate;

{ GET https://api.nbrb.by/exrates/rates?periodicity=0 — официальные курсы. }
function NbrbFetchRates(out ARates: TCurRates; out AError: string): Boolean;

{ Кросс-курс 1 ACurID = ARate ABaseCurID (1e8). Пара через BYN-пивот. }
function NbrbCrossRate(const ARates: TCurRates; const ACurID, ABaseCurID: string;
  out ARate: Int64): Boolean;

implementation

uses
  fphttpclient, opensslsockets, fpjson, jsonparser;

const
  OneRateSq = OneRate * OneRate;  // 1e16: 1e8², обратный курс BYN-пивота

resourcestring
  rsUnexpectedNbrb = 'Неожиданный ответ НБРБ';

function FindRate(const ARates: TCurRates; const ACurID: string; out ARate: Int64): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(ARates) do
    if ARates[I].CurID = ACurID then
    begin
      ARate := ARates[I].RateToByn;
      Exit(True);
    end;
  Result := False;
end;

function NbrbFetchRates(out ARates: TCurRates; out AError: string): Boolean;
var
  H: TFPHTTPClient;
  Raw: string;
  J: TJSONData;
  Arr: TJSONArray;
  I: Integer;
  Item: TJSONObject;
  Abbr: string;
  Scale: Integer;
  Official: Double;
  R: TCurRate;
begin
  Result := False;
  ARates := nil;
  AError := '';
  H := TFPHTTPClient.Create(nil);
  try
    H.AllowRedirect := True;
    H.AddHeader('User-Agent', 'mycoins/0.1');
    try
      Raw := H.Get('https://api.nbrb.by/exrates/rates?periodicity=0');
    except
      on E: Exception do
        AError := E.Message;
    end;
  finally
    H.Free;
  end;
  if AError <> '' then
    Exit;

  try
    J := GetJSON(Raw);
    try
      if not (J is TJSONArray) or (TJSONArray(J).Count = 0) then
      begin
        AError := rsUnexpectedNbrb;
        Exit;
      end;
      Arr := TJSONArray(J);
      SetLength(ARates, Arr.Count);
      for I := 0 to Arr.Count - 1 do
      begin
        if not (Arr.Items[I] is TJSONObject) then
        begin
          ARates := nil;
          AError := rsUnexpectedNbrb;
          Exit;
        end;
        Item := Arr.Items[I] as TJSONObject;
        Abbr := LowerCase(Trim(Item.Get('Cur_Abbreviation', '')));
        Scale := Item.Get('Cur_Scale', 1);
        Official := Item.Get('Cur_OfficialRate', 0.0);
        if (Abbr = '') or (Scale <= 0) or (Official <= 0) then
        begin
          ARates := nil;
          AError := rsUnexpectedNbrb;
          Exit;
        end;
        R.CurID := Abbr;
        R.RateToByn := Round(Official / Scale * ScaleRate);
        ARates[I] := R;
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

function NbrbCrossRate(const ARates: TCurRates; const ACurID, ABaseCurID: string;
  out ARate: Int64): Boolean;
var
  Rx, Ry: Int64;
begin
  Result := False;
  if ACurID = ABaseCurID then
  begin
    ARate := OneRate;
    Exit(True);
  end;
  if ABaseCurID = 'byn' then
  begin
    if FindRate(ARates, ACurID, Rx) then
    begin
      ARate := Rx;
      Result := True;
    end;
  end
  else if ACurID = 'byn' then
  begin
    if FindRate(ARates, ABaseCurID, Ry) then
    begin
      ARate := Round(OneRateSq / Ry);
      Result := True;
    end;
  end
  else if FindRate(ARates, ACurID, Rx) and FindRate(ARates, ABaseCurID, Ry) then
  begin
    ARate := Round(Rx / Ry * ScaleRate);
    Result := True;
  end;
end;

end.
