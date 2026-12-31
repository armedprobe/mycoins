unit CoreQuoteRefresh;

{$mode objfpc}{$H+}{$codepage utf8}

{ Фоновое обновление котировок (spec/4-integrations.md §4.3, §4.3.3).
  Без LCL. Один рабочий поток, не более одного запроса одновременно; поток
  открывает собственное соединение с базой данных. }

interface

uses
  Classes, SysUtils, SyncObjs, CoreTypes, CoreStore;

type
  TQuoteFetchFunc = function(const ACoinIDs: TQuoteCoinIDs; out AQuotes: TQuotes;
    out AError: string): Boolean;

  TQuoteRefreshResult = record
    UpdatedCount: Integer;
    MissingCoins: TQuoteCoinIDs;
    ErrorText: string;
  end;

  TQuoteRefreshDoneEvent = procedure(const AResult: TQuoteRefreshResult) of object;

  TQuoteRequestKind = (qrkFull, qrkCoin);

  TQuoteRequest = record
    Kind: TQuoteRequestKind;
    CoinID: string;
  end;

  TQuoteRequests = array of TQuoteRequest;

  TQuoteRefresher = class(TThread)
  private
    FDbPath: string;
    FFetch: TQuoteFetchFunc;
    FOnDone: TQuoteRefreshDoneEvent;
    FEvent: TEvent;
    FCrit: TCriticalSection;
    FQueue: TQuoteRequests;
    FActive: Boolean;
    FActiveKind: TQuoteRequestKind;
    FActiveCoin: string;
    FActiveCoins: TQuoteCoinIDs;
    FActiveGen: Integer;
    FGeneration: Integer;
    FInFetch: Boolean;
    FDetached: Boolean;
    FPending: array of TQuoteRefreshResult;
    function CoinCoveredLocked(const ACoinID: string): Boolean;
    function GetIsBusy: Boolean;
    function IsCurrent(AGen: Integer): Boolean;
    function PopRequest(out AReq: TQuoteRequest; out AGen: Integer): Boolean;
    function InFetch: Boolean;
    procedure AddRequestLocked(AKind: TQuoteRequestKind;
      const ACoinID: string);
    procedure PruneCoveredLocked(const ACoins: TQuoteCoinIDs);
    procedure ClearActiveLocked;
    procedure CloseStore(const AStore: TStore);
    procedure ProcessRequest(const AReq: TQuoteRequest; AGen: Integer);
    procedure Publish(const AResult: TQuoteRefreshResult);
    procedure DeliverPending;
  public
    constructor Create(const ADbPath: string; AFetch: TQuoteFetchFunc);
    destructor Destroy; override;
    property OnDone: TQuoteRefreshDoneEvent read FOnDone write FOnDone;
    property IsBusy: Boolean read GetIsBusy;
    function RequestFull: Boolean;
    { True — монета охвачена текущим запросом или поставлена в очередь. }
    function RequestCoin(const ACoinID: string): Boolean;
    procedure Cancel;
  protected
    procedure Execute; override;
  end;

implementation

resourcestring
  rsQuoteFetchFailed = 'не удалось получить котировки';
  rsQuoteNoData = 'нет данных в ответе';

function ContainsCoin(const ACoins: TQuoteCoinIDs; const ACoinID: string): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(ACoins) do
    if ACoins[I] = ACoinID then
      Exit(True);
  Result := False;
end;

function CopyCoins(const ACoins: TQuoteCoinIDs): TQuoteCoinIDs;
begin
  Result := Copy(ACoins, 0, Length(ACoins));
end;

{ TQuoteRefresher }

constructor TQuoteRefresher.Create(const ADbPath: string; AFetch: TQuoteFetchFunc);
begin
  inherited Create(True);
  FDbPath := ADbPath;
  FFetch := AFetch;
  FOnDone := nil;
  FCrit := TCriticalSection.Create;
  FEvent := TEvent.Create(nil, True, False, '');
  FQueue := nil;
  FActive := False;
  FActiveKind := qrkFull;
  FActiveCoin := '';
  FActiveCoins := nil;
  FActiveGen := -1;
  FGeneration := 0;
  FInFetch := False;
  FDetached := False;
  FPending := nil;
  FreeOnTerminate := False;
  Start;
end;

destructor TQuoteRefresher.Destroy;
begin
  if FDetached then
  begin
    TThread.RemoveQueuedEvents(Self);
    FEvent.Free;
    FCrit.Free;
    inherited Destroy;
    Exit;
  end;
  Cancel;
  if InFetch then
  begin
    FDetached := True;
    FCrit.Enter;
    try
      FOnDone := nil;
      FPending := nil;
    finally
      FCrit.Leave;
    end;
    TThread.RemoveQueuedEvents(Self);
    FreeOnTerminate := True;
    Terminate;
    FEvent.SetEvent;
    Exit;
  end;
  Terminate;
  FEvent.SetEvent;
  WaitFor;
  TThread.RemoveQueuedEvents(Self);
  FEvent.Free;
  FCrit.Free;
  inherited Destroy;
end;

procedure TQuoteRefresher.ClearActiveLocked;
begin
  FActive := False;
  FActiveCoins := nil;
  FActiveCoin := '';
  FActiveGen := -1;
end;

procedure TQuoteRefresher.CloseStore(const AStore: TStore);
begin
  if Assigned(AStore) then
  begin
    try
      AStore.Close;
    except
    end;
  end;
end;

procedure TQuoteRefresher.AddRequestLocked(AKind: TQuoteRequestKind;
  const ACoinID: string);
begin
  SetLength(FQueue, Length(FQueue) + 1);
  FQueue[High(FQueue)].Kind := AKind;
  FQueue[High(FQueue)].CoinID := ACoinID;
  FEvent.SetEvent;
end;

function TQuoteRefresher.CoinCoveredLocked(const ACoinID: string): Boolean;
var
  I: Integer;
begin
  if FActive then
  begin
    if (FActiveKind = qrkFull) and ContainsCoin(FActiveCoins, ACoinID) then
      Exit(True);
    if (FActiveKind = qrkCoin) and (FActiveCoin = ACoinID) then
      Exit(True);
  end;
  for I := 0 to High(FQueue) do
    if (FQueue[I].Kind = qrkCoin) and (FQueue[I].CoinID = ACoinID) then
      Exit(True);
  Result := False;
end;

procedure TQuoteRefresher.PruneCoveredLocked(const ACoins: TQuoteCoinIDs);
var
  I: Integer;
  Keep: TQuoteRequests;
begin
  Keep := nil;
  for I := 0 to High(FQueue) do
  begin
    if (FQueue[I].Kind = qrkCoin)
      and ContainsCoin(ACoins, FQueue[I].CoinID) then
      Continue;
    SetLength(Keep, Length(Keep) + 1);
    Keep[High(Keep)] := FQueue[I];
  end;
  FQueue := Keep;
end;

function TQuoteRefresher.IsCurrent(AGen: Integer): Boolean;
begin
  FCrit.Enter;
  try
    Result := (FGeneration = AGen) and (not Terminated);
  finally
    FCrit.Leave;
  end;
end;

function TQuoteRefresher.InFetch: Boolean;
begin
  FCrit.Enter;
  try
    Result := FInFetch;
  finally
    FCrit.Leave;
  end;
end;

function TQuoteRefresher.GetIsBusy: Boolean;
begin
  FCrit.Enter;
  try
    Result := FActive or (Length(FQueue) > 0);
  finally
    FCrit.Leave;
  end;
end;

function TQuoteRefresher.RequestFull: Boolean;
var
  I: Integer;
begin
  FCrit.Enter;
  try
    if FActive and (FActiveKind = qrkFull) then
      Exit(False);
    for I := 0 to High(FQueue) do
      if FQueue[I].Kind = qrkFull then
        Exit(False);
    AddRequestLocked(qrkFull, '');
    Result := True;
  finally
    FCrit.Leave;
  end;
end;

function TQuoteRefresher.RequestCoin(const ACoinID: string): Boolean;
begin
  if Trim(ACoinID) = '' then
    Exit(False);
  FCrit.Enter;
  try
    if CoinCoveredLocked(ACoinID) then
      Exit(True);
    AddRequestLocked(qrkCoin, ACoinID);
    Result := True;
  finally
    FCrit.Leave;
  end;
end;

procedure TQuoteRefresher.Cancel;
begin
  FCrit.Enter;
  try
    Inc(FGeneration);
    FQueue := nil;
    ClearActiveLocked;
  finally
    FCrit.Leave;
  end;
end;

function TQuoteRefresher.PopRequest(out AReq: TQuoteRequest;
  out AGen: Integer): Boolean;
var
  I: Integer;
begin
  FCrit.Enter;
  try
    if Length(FQueue) = 0 then
      Exit(False);
    AReq := FQueue[0];
    for I := 1 to High(FQueue) do
      FQueue[I - 1] := FQueue[I];
    SetLength(FQueue, Length(FQueue) - 1);
    FActive := True;
    FActiveKind := AReq.Kind;
    FActiveCoin := AReq.CoinID;
    FActiveCoins := nil;
    AGen := FGeneration;
    FActiveGen := AGen;
    Result := True;
  finally
    FCrit.Leave;
  end;
end;

procedure TQuoteRefresher.Publish(const AResult: TQuoteRefreshResult);
begin
  FCrit.Enter;
  try
    SetLength(FPending, Length(FPending) + 1);
    FPending[High(FPending)] := AResult;
  finally
    FCrit.Leave;
  end;
  TThread.Queue(Self, @DeliverPending);
end;

procedure TQuoteRefresher.DeliverPending;
var
  List: array of TQuoteRefreshResult;
  Handler: TQuoteRefreshDoneEvent;
  I: Integer;
begin
  FCrit.Enter;
  try
    List := FPending;
    FPending := nil;
    Handler := FOnDone;
  finally
    FCrit.Leave;
  end;
  if Assigned(Handler) then
    for I := 0 to High(List) do
      Handler(List[I]);
end;

procedure TQuoteRefresher.ProcessRequest(const AReq: TQuoteRequest; AGen: Integer);
var
  Store: TStore;
  Used: TCoinRefs;
  UsedIDs, Coins, Missing: TQuoteCoinIDs;
  RawQuotes, ToSave: TQuotes;
  Q: TQuote;
  Err: string;
  Res: TQuoteRefreshResult;
  I, J: Integer;
  FetchOk, Found, Current: Boolean;
  FetchedAt: string;
begin
  Store := nil;
  Res := Default(TQuoteRefreshResult);
  try
    try
      if not IsCurrent(AGen) then
        Exit;
      Store := TStore.Create;
      try
        Store.Open(FDbPath);
        Used := Store.ListUsedCoins;
      finally
        CloseStore(Store);
      end;
      SetLength(UsedIDs, Length(Used));
      for I := 0 to High(Used) do
        UsedIDs[I] := Used[I].ID;
      if AReq.Kind = qrkFull then
        Coins := UsedIDs
      else
      begin
        Coins := nil;
        if ContainsCoin(UsedIDs, AReq.CoinID) then
        begin
          SetLength(Coins, 1);
          Coins[0] := AReq.CoinID;
        end;
      end;
      if Length(Coins) = 0 then
      begin
        if IsCurrent(AGen) then
          Publish(Res);
        Exit;
      end;

      FCrit.Enter;
      try
        if FGeneration <> AGen then
          Exit;
        if AReq.Kind = qrkFull then
        begin
          FActiveCoins := CopyCoins(Coins);
          PruneCoveredLocked(Coins);
        end
        else
        begin
          SetLength(FActiveCoins, 1);
          FActiveCoins[0] := AReq.CoinID;
        end;
      finally
        FCrit.Leave;
      end;

      RawQuotes := nil;
      Err := '';
      FetchOk := False;
      FCrit.Enter;
      try
        if (FGeneration <> AGen) or Terminated then
          Exit;
        FInFetch := True;
      finally
        FCrit.Leave;
      end;
      try
        try
          FetchOk := FFetch(Coins, RawQuotes, Err);
        except
          on E: Exception do
          begin
            FetchOk := False;
            Err := E.Message;
            RawQuotes := nil;
          end;
        end;
      finally
        FCrit.Enter;
        try
          FInFetch := False;
        finally
          FCrit.Leave;
        end;
      end;
      if not IsCurrent(AGen) then
        Exit;

      Res := Default(TQuoteRefreshResult);
      if not FetchOk then
      begin
        if Trim(Err) = '' then
          Err := rsQuoteFetchFailed;
        Res.ErrorText := Err;
        Publish(Res);
        Exit;
      end;

      FetchedAt := UtcNowIso;
      ToSave := nil;
      Missing := nil;
      for I := 0 to High(Coins) do
      begin
        Found := False;
        for J := 0 to High(RawQuotes) do
          if (RawQuotes[J].CoinID = Coins[I]) and (RawQuotes[J].Price > 0) then
          begin
            Q := RawQuotes[J];
            Q.CoinID := Coins[I];
            Q.CurID := DefaultBaseCur;
            Q.FetchedAt := FetchedAt;
            SetLength(ToSave, Length(ToSave) + 1);
            ToSave[High(ToSave)] := Q;
            Found := True;
            Break;
          end;
        if not Found then
        begin
          SetLength(Missing, Length(Missing) + 1);
          Missing[High(Missing)] := Coins[I];
        end;
      end;
      Res.UpdatedCount := Length(ToSave);
      Res.MissingCoins := Missing;
      if (Length(ToSave) = 0) and (Length(Missing) > 0) then
      begin
        Res.ErrorText := rsQuoteNoData;
        if IsCurrent(AGen) then
          Publish(Res);
        Exit;
      end;

      if not IsCurrent(AGen) then
        Exit;
      if Length(ToSave) > 0 then
        Store.Open(FDbPath);
      Current := False;
      FCrit.Enter;
      try
        if (FGeneration = AGen) and (not Terminated) then
        begin
          Current := True;
          try
            if Length(ToSave) > 0 then
              Store.SaveQuotes(ToSave);
          except
            on E: Exception do
            begin
              Res.UpdatedCount := 0;
              Res.MissingCoins := nil;
              Res.ErrorText := E.Message;
            end;
          end;
        end;
      finally
        FCrit.Leave;
      end;
      CloseStore(Store);
      if Current then
        Publish(Res);
    except
      on E: Exception do
      begin
        Res := Default(TQuoteRefreshResult);
        Res.ErrorText := E.Message;
        if IsCurrent(AGen) then
          Publish(Res);
      end;
    end;
  finally
    CloseStore(Store);
    Store.Free;
  end;
end;

procedure TQuoteRefresher.Execute;
var
  Req: TQuoteRequest;
  Gen: Integer;
begin
  while not Terminated do
  begin
    FEvent.WaitFor(INFINITE);
    if Terminated then
      Break;
    FEvent.ResetEvent;
    while not Terminated do
    begin
      if not PopRequest(Req, Gen) then
        Break;
      ProcessRequest(Req, Gen);
      FCrit.Enter;
      try
        if FActive and (FActiveGen = Gen) then
          ClearActiveLocked;
      finally
        FCrit.Leave;
      end;
    end;
  end;
end;

end.
