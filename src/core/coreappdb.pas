unit CoreAppDb;

{$mode objfpc}{$H+}{$codepage utf8}

{ Служебная база приложения app.db (spec/8-app-schema.dbml, spec/3-user-story.md
  §3.11): постоянные параметры запуска — путь последней открытой базы учёта и
  список «Последние». Без LCL. }

interface

uses
  Classes, SysUtils, db, sqldb, sqlite3conn, CoreTypes;

type
  TRecentPaths = array of string;

  TAppDb = class
  private
    FConn: TSQLite3Connection;
    FTran: TSQLTransaction;
    FQ: TSQLQuery;
    FPath: string;
    FOpen: Boolean;
    procedure ExecDirect(const ASQL: string);
    procedure SetParam(const AName, AValue: string);
    function PathMatches(const A, B: string): Boolean;
    procedure DeleteRecentByPath(const APath: string);
    procedure InsertRecentTop(const APath: string);
    procedure TruncateRecent;
    procedure SetLastUnsafe(const APath: string);
    procedure ClearLastUnsafe;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Open(const APath: string);
    procedure Close;

    function GetLastDbPath: string;
    procedure SetLastDbPath(const APath: string);
    function RecentPaths: TRecentPaths;
    procedure RecordOpen(const APath: string);
    procedure RecordMove(const AOldPath, ANewPath: string);
    procedure TouchRecentIfPresent(const APath: string);
    procedure RemoveRecent(const APath: string);
    procedure PruneMissing;
    function StartupDbPath(const ACmdDbPath: string; out ADbPath: string): Boolean;
  end;

implementation

const
  LastDbSetting = 'last_db_path';
  MaxRecent = 10;

resourcestring
  rsCreateFailed = 'Не удалось создать служебную базу %s: %s';
  rsOpenFailed = 'Не удалось открыть служебную базу %s: %s';
  rsInvalid = 'Служебная база %s повреждена или не является служебной базой: %s';
  rsDbError = 'Ошибка служебной базы %s: %s';

function ValidateServiceDb(const APath: string; out AErr: string): Boolean;
var
  C: TSQLite3Connection;
  T: TSQLTransaction;
  Q: TSQLQuery;
  Count: Integer;
begin
  Result := False;
  AErr := '';
  C := TSQLite3Connection.Create(nil);
  T := TSQLTransaction.Create(nil);
  Q := TSQLQuery.Create(nil);
  try
    C.DatabaseName := APath;
    C.OpenFlags := [sofReadOnly];
    C.Transaction := T;
    T.DataBase := C;
    Q.DataBase := C;
    Q.Transaction := T;
    try
      C.Open;
      T.StartTransaction;
      Q.SQL.Text := 'SELECT name FROM sqlite_master WHERE type = ''table'''
        + ' AND name IN (''setting'', ''recentdb'')';
      Q.Open;
      Count := 0;
      while not Q.EOF do
      begin
        Inc(Count);
        Q.Next;
      end;
      Q.Close;
      if Count <> 2 then
      begin
        AErr := 'нет обязательных таблиц';
        Exit;
      end;
      Q.SQL.Text := 'SELECT setting_id, setting_value FROM setting LIMIT 0';
      Q.Open;
      Q.Close;
      Q.SQL.Text := 'SELECT recentdb_id, path FROM recentdb LIMIT 0';
      Q.Open;
      Q.Close;
      T.Commit;
      Result := True;
    except
      on E: Exception do
        AErr := E.Message;
    end;
  finally
    try
      if T.Active then
        T.Rollback;
    except
      { ошибка чтения важнее }
    end;
    Q.Free;
    T.Free;
    C.Free;
  end;
end;

{ TAppDb }

constructor TAppDb.Create;
begin
  inherited Create;
  FConn := TSQLite3Connection.Create(nil);
  FTran := TSQLTransaction.Create(nil);
  FQ := TSQLQuery.Create(nil);
  FConn.Transaction := FTran;
  FTran.DataBase := FConn;
  FQ.DataBase := FConn;
  FQ.Transaction := FTran;
  FOpen := False;
end;

destructor TAppDb.Destroy;
begin
  Close;
  FQ.Free;
  FTran.Free;
  FConn.Free;
  inherited Destroy;
end;

procedure TAppDb.SetParam(const AName, AValue: string);
begin
  FQ.Params.ParamByName(AName).AsString := AValue;
end;

procedure TAppDb.ExecDirect(const ASQL: string);
begin
  FQ.Close;
  FQ.SQL.Text := ASQL;
  FQ.ExecSQL;
end;

procedure TAppDb.Close;
begin
  if Assigned(FQ) then
    FQ.Close;
  if Assigned(FConn) and FConn.Connected then
    FConn.Close;
  FOpen := False;
end;

procedure TAppDb.Open(const APath: string);
var
  Exists: Boolean;
  Err: string;
begin
  Close;
  if Trim(APath) = '' then
    raise EAppError.Create('Не указан путь к служебной базе');
  FPath := ExpandFileName(APath);
  Exists := FileExists(FPath);
  if Exists then
  begin
    if not ValidateServiceDb(FPath, Err) then
      raise EAppError.Create(Format(rsInvalid, [FPath, Err]));
    FConn.DatabaseName := FPath;
    FConn.OpenFlags := [sofReadWrite];
    try
      FConn.Open;
      FOpen := True;
    except
      on E: Exception do
        raise EAppError.Create(Format(rsOpenFailed, [FPath, E.Message]));
    end;
    Exit;
  end;

  try
    if not ForceDirectories(ExtractFileDir(FPath)) then
      raise Exception.Create('не удалось создать каталог');
    FConn.DatabaseName := FPath;
    FConn.OpenFlags := [sofReadWrite, sofCreate];
    FConn.Open;
    FQ.Transaction := FTran;
    FTran.StartTransaction;
    try
      ExecDirect('CREATE TABLE IF NOT EXISTS setting ('
        + ' setting_id TEXT PRIMARY KEY,'
        + ' setting_value TEXT)');
      ExecDirect('CREATE TABLE IF NOT EXISTS recentdb ('
        + ' recentdb_id INTEGER PRIMARY KEY AUTOINCREMENT,'
        + ' path TEXT NOT NULL UNIQUE)');
      FTran.Commit;
    except
      try
        if FTran.Active then
          FTran.Rollback;
      except
      end;
      raise;
    end;
    FOpen := True;
  except
    on E: Exception do
    begin
      try
        if FConn.Connected then
          FConn.Close;
      except
      end;
      if FileExists(FPath) then
        DeleteFile(FPath);
      raise EAppError.Create(Format(rsCreateFailed, [FPath, E.Message]));
    end;
  end;
end;

procedure TAppDb.SetLastDbPath(const APath: string);
begin
  if not FOpen then
    raise EAppError.Create(Format(rsDbError, [FPath, 'база не открыта']));
  FTran.StartTransaction;
  try
    SetLastUnsafe(ExpandFileName(APath));
    FTran.Commit;
  except
    on E: Exception do
    begin
      try
        if FTran.Active then
          FTran.Rollback;
      except
      end;
      raise EAppError.Create(Format(rsDbError, [FPath, E.Message]));
    end;
  end;
end;

procedure TAppDb.SetLastUnsafe(const APath: string);
begin
  FQ.Close;
  FQ.SQL.Text := 'INSERT INTO setting(setting_id, setting_value) VALUES(:id, :v)'
    + ' ON CONFLICT(setting_id) DO UPDATE SET setting_value = excluded.setting_value';
  SetParam('id', LastDbSetting);
  SetParam('v', APath);
  FQ.ExecSQL;
end;

procedure TAppDb.ClearLastUnsafe;
begin
  FQ.Close;
  FQ.SQL.Text := 'DELETE FROM setting WHERE setting_id = :id';
  SetParam('id', LastDbSetting);
  FQ.ExecSQL;
end;

function TAppDb.GetLastDbPath: string;
begin
  if not FOpen then
  begin
    Result := '';
    Exit;
  end;
  FQ.Close;
  FQ.SQL.Text := 'SELECT setting_value FROM setting WHERE setting_id = :id';
  SetParam('id', LastDbSetting);
  FTran.StartTransaction;
  try
    FQ.Open;
    if FQ.EOF or FQ.FieldByName('setting_value').IsNull then
      Result := ''
    else
      Result := FQ.FieldByName('setting_value').AsString;
  finally
    FQ.Close;
    if FTran.Active then
      FTran.Commit;
  end;
end;

function TAppDb.RecentPaths: TRecentPaths;
begin
  Result := nil;
  if not FOpen then
    Exit;
  FQ.Close;
  FQ.SQL.Text := 'SELECT path FROM recentdb ORDER BY recentdb_id DESC';
  FTran.StartTransaction;
  try
    FQ.Open;
    while not FQ.EOF do
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := FQ.FieldByName('path').AsString;
      FQ.Next;
    end;
  finally
    FQ.Close;
    if FTran.Active then
      FTran.Commit;
  end;
end;

function TAppDb.PathMatches(const A, B: string): Boolean;
begin
  Result := SameFileName(ExpandFileName(A), ExpandFileName(B));
end;

procedure TAppDb.DeleteRecentByPath(const APath: string);
var
  P: string;
  ID: Int64;
begin
  FQ.Close;
  FQ.SQL.Text := 'SELECT recentdb_id, path FROM recentdb ORDER BY recentdb_id DESC';
  FQ.Open;
  try
    while not FQ.EOF do
    begin
      P := FQ.FieldByName('path').AsString;
      ID := FQ.FieldByName('recentdb_id').AsLargeInt;
      if PathMatches(P, APath) then
      begin
        FQ.Close;
        FQ.SQL.Text := 'DELETE FROM recentdb WHERE recentdb_id = :id';
        FQ.Params.ParamByName('id').AsLargeInt := ID;
        FQ.ExecSQL;
        FQ.SQL.Text := 'SELECT recentdb_id, path FROM recentdb ORDER BY recentdb_id DESC';
        FQ.Open;
        Continue;
      end;
      FQ.Next;
    end;
  finally
    FQ.Close;
  end;
end;

procedure TAppDb.InsertRecentTop(const APath: string);
begin
  FQ.Close;
  FQ.SQL.Text := 'INSERT INTO recentdb(path) VALUES(:p)';
  SetParam('p', ExpandFileName(APath));
  FQ.ExecSQL;
end;

procedure TAppDb.TruncateRecent;
begin
  FQ.Close;
  FQ.SQL.Text := 'DELETE FROM recentdb WHERE recentdb_id NOT IN'
    + ' (SELECT recentdb_id FROM recentdb ORDER BY recentdb_id DESC LIMIT :n)';
  FQ.Params.ParamByName('n').AsInteger := MaxRecent;
  FQ.ExecSQL;
end;

procedure TAppDb.RecordOpen(const APath: string);
var
  P: string;
begin
  if not FOpen then
    raise EAppError.Create(Format(rsDbError, [FPath, 'база не открыта']));
  P := ExpandFileName(APath);
  FTran.StartTransaction;
  try
    DeleteRecentByPath(P);
    InsertRecentTop(P);
    TruncateRecent;
    SetLastUnsafe(P);
    FTran.Commit;
  except
    on E: Exception do
    begin
      try
        if FTran.Active then
          FTran.Rollback;
      except
      end;
      raise EAppError.Create(Format(rsDbError, [FPath, E.Message]));
    end;
  end;
end;

procedure TAppDb.RecordMove(const AOldPath, ANewPath: string);
var
  P: string;
begin
  if not FOpen then
    raise EAppError.Create(Format(rsDbError, [FPath, 'база не открыта']));
  P := ExpandFileName(ANewPath);
  FTran.StartTransaction;
  try
    DeleteRecentByPath(AOldPath);
    DeleteRecentByPath(P);
    InsertRecentTop(P);
    TruncateRecent;
    SetLastUnsafe(P);
    FTran.Commit;
  except
    on E: Exception do
    begin
      try
        if FTran.Active then
          FTran.Rollback;
      except
      end;
      raise EAppError.Create(Format(rsDbError, [FPath, E.Message]));
    end;
  end;
end;

procedure TAppDb.TouchRecentIfPresent(const APath: string);
var
  Found: Boolean;
  P: string;
begin
  if not FOpen then
    raise EAppError.Create(Format(rsDbError, [FPath, 'база не открыта']));
  FTran.StartTransaction;
  try
    Found := False;
    FQ.Close;
    FQ.SQL.Text := 'SELECT path FROM recentdb';
    FQ.Open;
    while not FQ.EOF do
    begin
      P := FQ.FieldByName('path').AsString;
      if PathMatches(P, APath) then
      begin
        Found := True;
        Break;
      end;
      FQ.Next;
    end;
    FQ.Close;
    if Found then
    begin
      DeleteRecentByPath(APath);
      InsertRecentTop(APath);
      TruncateRecent;
    end;
    FTran.Commit;
  except
    on E: Exception do
    begin
      try
        if FTran.Active then
          FTran.Rollback;
      except
      end;
      raise EAppError.Create(Format(rsDbError, [FPath, E.Message]));
    end;
  end;
end;

procedure TAppDb.RemoveRecent(const APath: string);
var
  Last: string;
begin
  if not FOpen then
    raise EAppError.Create(Format(rsDbError, [FPath, 'база не открыта']));
  FTran.StartTransaction;
  try
    DeleteRecentByPath(APath);
    Last := '';
    FQ.Close;
    FQ.SQL.Text := 'SELECT setting_value FROM setting WHERE setting_id = :id';
    SetParam('id', LastDbSetting);
    FQ.Open;
    if (not FQ.EOF) and (not FQ.FieldByName('setting_value').IsNull) then
      Last := FQ.FieldByName('setting_value').AsString;
    FQ.Close;
    if (Last <> '') and PathMatches(Last, APath) then
      ClearLastUnsafe;
    FTran.Commit;
  except
    on E: Exception do
    begin
      try
        if FTran.Active then
          FTran.Rollback;
      except
      end;
      raise EAppError.Create(Format(rsDbError, [FPath, E.Message]));
    end;
  end;
end;

procedure TAppDb.PruneMissing;
var
  Missing: TRecentPaths;
  I: Integer;
  Last: string;
  HasLast: Boolean;
begin
  if not FOpen then
    Exit;
  FTran.StartTransaction;
  try
    Missing := nil;
    FQ.Close;
    FQ.SQL.Text := 'SELECT path FROM recentdb ORDER BY recentdb_id DESC';
    FQ.Open;
    while not FQ.EOF do
    begin
      if not FileExists(FQ.FieldByName('path').AsString) then
      begin
        SetLength(Missing, Length(Missing) + 1);
        Missing[High(Missing)] := FQ.FieldByName('path').AsString;
      end;
      FQ.Next;
    end;
    FQ.Close;
    for I := 0 to High(Missing) do
      DeleteRecentByPath(Missing[I]);

    Last := '';
    HasLast := False;
    FQ.Close;
    FQ.SQL.Text := 'SELECT setting_value FROM setting WHERE setting_id = :id';
    SetParam('id', LastDbSetting);
    FQ.Open;
    if (not FQ.EOF) and (not FQ.FieldByName('setting_value').IsNull) then
    begin
      Last := FQ.FieldByName('setting_value').AsString;
      HasLast := True;
    end;
    FQ.Close;
    if HasLast and ((Last = '') or not FileExists(Last)) then
      ClearLastUnsafe;
    FTran.Commit;
  except
    on E: Exception do
    begin
      try
        if FTran.Active then
          FTran.Rollback;
      except
      end;
      raise EAppError.Create(Format(rsDbError, [FPath, E.Message]));
    end;
  end;
end;

function TAppDb.StartupDbPath(const ACmdDbPath: string;
  out ADbPath: string): Boolean;
var
  Last: string;
begin
  ADbPath := '';
  if ACmdDbPath <> '' then
  begin
    ADbPath := ACmdDbPath;
    Result := True;
    Exit;
  end;
  PruneMissing;
  Last := GetLastDbPath;
  if (Last <> '') and FileExists(Last) then
  begin
    ADbPath := Last;
    Result := True;
  end
  else
    Result := False;
end;

end.
