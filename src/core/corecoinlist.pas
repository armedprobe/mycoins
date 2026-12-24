unit CoreCoinList;

{$mode objfpc}{$H+}{$codepage utf8}

{ Отбор монет каталога CoinGecko (spec/4-integrations.md, §4.2.3). Без LCL. }

interface

uses
  Classes, SysUtils, CoreTypes;

const
  { Порог капитализации справочника: монеты ниже $20M не загружаются. }
  MinCoinMarketCapUSD = 20000000;

{ ALoaded — монеты в порядке ответа CoinGecko, то есть по убыванию капитализации;
  MarketCap — капитализация в USD целиком.
  AUsed — монеты из сделок с данными справочника.
  Возвращает итоговый состав справочника: все монеты из сделок и отобранные
  монеты каталога. Ошибок отбора не возвращает: при конфликте тикеров монета из
  сделок сохраняет тикер из справочника (spec/4-integrations.md §4.2.3). }
function PickCatalogCoins(const ALoaded, AUsed: TCoinRefs): TCoinRefs;

implementation

type
  TUsedCoin = record
    ID: string;
    StoredSym: string;
    HasCatalog: Boolean;
    CatalogSym: string;
    MarketCap: Int64;
    LoadedIndex: Integer;
    Blocked: Boolean;
    AssignedCatalog: Boolean;
  end;

function IsLoadedCoin(const C: TCoinRef): Boolean;
begin
  Result := (Trim(C.Symbol) <> '') and (C.MarketCap >= MinCoinMarketCapUSD);
end;

function PickCatalogCoins(const ALoaded, AUsed: TCoinRefs): TCoinRefs;
var
  Used: array of TUsedCoin;
  StoredOwner, Reserved, PickedIDs: TStringList;
  I, J, N, OwnerIdx, BestIdx, PickedIdx: Integer;
  C: TCoinRef;
  Sym: string;
begin
  Result := nil;
  StoredOwner := TStringList.Create;
  Reserved := TStringList.Create;
  PickedIDs := TStringList.Create;
  try
    SetLength(Used, Length(AUsed));
    for I := 0 to High(Used) do
    begin
      Used[I].ID := AUsed[I].ID;
      Used[I].StoredSym := LowerCase(Trim(AUsed[I].Symbol));
      Used[I].HasCatalog := False;
      Used[I].CatalogSym := '';
      Used[I].MarketCap := 0;
      Used[I].LoadedIndex := -1;
      Used[I].Blocked := False;
      Used[I].AssignedCatalog := False;
      if Used[I].StoredSym <> '' then
        StoredOwner.Values[Used[I].StoredSym] := IntToStr(I);
    end;

    { Тикер из каталога берётся, только если монета загружена с капитализацией
      не ниже порога. }
    for I := 0 to High(Used) do
      for J := 0 to High(ALoaded) do
        if (ALoaded[J].ID = Used[I].ID) and IsLoadedCoin(ALoaded[J]) then
        begin
          Used[I].HasCatalog := True;
          Used[I].CatalogSym := LowerCase(Trim(ALoaded[J].Symbol));
          Used[I].MarketCap := ALoaded[J].MarketCap;
          Used[I].LoadedIndex := J;
          Break;
        end;

    { Тикер каталога не присваивается, если он сохранён в справочнике за другой
      монетой из сделок. }
    for I := 0 to High(Used) do
    begin
      if not Used[I].HasCatalog then
        Continue;
      Sym := Used[I].CatalogSym;
      OwnerIdx := -1;
      if StoredOwner.Values[Sym] <> '' then
        OwnerIdx := StrToInt(StoredOwner.Values[Sym]);
      if (OwnerIdx >= 0) and (OwnerIdx <> I) then
        Used[I].Blocked := True;
    end;

    { Если тикер каталога претендуют несколько монет из сделок, его получает
      монета с наибольшей капитализацией. }
    for I := 0 to High(Used) do
    begin
      if (not Used[I].HasCatalog) or Used[I].Blocked then
        Continue;
      BestIdx := I;
      for J := 0 to High(Used) do
        if (J <> I) and Used[J].HasCatalog and (not Used[J].Blocked)
          and (Used[J].CatalogSym = Used[I].CatalogSym) then
          if (Used[J].MarketCap > Used[BestIdx].MarketCap)
            or ((Used[J].MarketCap = Used[BestIdx].MarketCap)
            and (Used[J].LoadedIndex < Used[BestIdx].LoadedIndex)) then
            BestIdx := J;
      if BestIdx = I then
        Used[I].AssignedCatalog := True;
    end;

    { Занятыми считаются и сохранённые тикеры монет из сделок: освобождённый
      тикер другая монета получит при следующем обновлении. }
    for I := 0 to High(Used) do
    begin
      if Used[I].StoredSym <> '' then
        Reserved.Add(Used[I].StoredSym);
      if Used[I].HasCatalog and Used[I].AssignedCatalog then
        Reserved.Add(Used[I].CatalogSym);
    end;

    SetLength(Result, Length(ALoaded) + Length(Used));
    N := 0;
    for I := 0 to High(ALoaded) do
    begin
      C := ALoaded[I];
      if not IsLoadedCoin(C) then
        Continue;
      Sym := LowerCase(Trim(C.Symbol));
      C.Symbol := Sym;

      OwnerIdx := -1;
      for J := 0 to High(Used) do
        if Used[J].ID = C.ID then
        begin
          OwnerIdx := J;
          Break;
        end;
      if OwnerIdx >= 0 then
      begin
        if Used[OwnerIdx].LoadedIndex <> I then
          Continue;
        Result[N] := C;
        if not Used[OwnerIdx].AssignedCatalog then
          Result[N].Symbol := Used[OwnerIdx].StoredSym;
        Inc(N);
        Continue;
      end;

      { Остальные монеты каталога: тикер монеты из сделок не занимают. }
      if Reserved.IndexOf(Sym) >= 0 then
        Continue;
      if PickedIDs.IndexOf(C.ID) >= 0 then
        Continue;
      PickedIdx := -1;
      for J := 0 to N - 1 do
        if Result[J].Symbol = Sym then
        begin
          PickedIdx := J;
          Break;
        end;
      if PickedIdx >= 0 then
      begin
        if C.MarketCap > Result[PickedIdx].MarketCap then
        begin
          PickedIDs.Delete(PickedIDs.IndexOf(Result[PickedIdx].ID));
          Result[PickedIdx] := C;
          PickedIDs.Add(C.ID);
        end;
        Continue;
      end;
      PickedIDs.Add(C.ID);
      Result[N] := C;
      Inc(N);
    end;

    { Монеты из сделок вне загруженного списка остаются с тикером из справочника. }
    for I := 0 to High(Used) do
      if Used[I].LoadedIndex < 0 then
      begin
        C := AUsed[I];
        C.Symbol := Used[I].StoredSym;
        Result[N] := C;
        Inc(N);
      end;
    SetLength(Result, N);
  finally
    PickedIDs.Free;
    Reserved.Free;
    StoredOwner.Free;
  end;
end;

end.
