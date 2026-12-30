unit TestAppDb;

{$mode objfpc}{$H+}{$codepage utf8}

interface

uses
  fpcunit, testregistry, SysUtils, Classes, db, sqldb, sqlite3conn,
  CoreTypes, CoreAppDb;

type
  TTestAppDb = class(TTestCase)
  private
    FDir: string;
    FPath: string;
    FDb: TAppDb;
    procedure DeleteDir;
    function ReadBytes(const APath: string): string;
    procedure WriteForeignSqlite(const APath, ASQL: string);
    function TouchFile(const AName: string): string;
    function SqliteHasTable(const APath, ATable: string): Boolean;
  protected
    procedure SetUp; override;
    procedure TearDown; override;
  published
    procedure TestCreateNewDb;
    procedure TestRejectsForeignFile;
    procedure TestRejectsCorruptFile;
    procedure TestRejectsWrongSchema;
    procedure TestRecordOpenMovesTopAndDedupes;
    procedure TestLastListMax10;
    procedure TestRecordMoveRemovesOld;
    procedure TestPruneMissing;
    procedure TestRemoveFromLastList;
    procedure TestTouchLastListIfPresent;
    procedure TestPruneClearsLastOutsideList;
    procedure TestStartupDbPath;
  end;

implementation

procedure TTestAppDb.SetUp;
begin
  FDir := GetTempDir + 'mycoins_appdb_' + IntToStr(Random(1000000000));
  ForceDirectories(FDir);
  FPath := FDir + PathDelim + 'app.db';
  FDb := TAppDb.Create;
end;

procedure TTestAppDb.TearDown;
begin
  FDb.Free;
  DeleteDir;
end;

procedure TTestAppDb.DeleteDir;
var
  SR: TSearchRec;
begin
  if FindFirst(FDir + PathDelim + '*', faAnyFile, SR) = 0 then
  begin
    repeat
      if (SR.Name <> '.') and (SR.Name <> '..') then
        DeleteFile(FDir + PathDelim + SR.Name);
    until FindNext(SR) <> 0;
    FindClose(SR);
  end;
  RemoveDir(FDir);
end;

function TTestAppDb.ReadBytes(const APath: string): string;
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, FS.Size);
    if FS.Size > 0 then
      FS.ReadBuffer(Result[1], FS.Size);
  finally
    FS.Free;
  end;
end;

procedure TTestAppDb.WriteForeignSqlite(const APath, ASQL: string);
var
  C: TSQLite3Connection;
  T: TSQLTransaction;
begin
  C := TSQLite3Connection.Create(nil);
  T := TSQLTransaction.Create(nil);
  try
    C.DatabaseName := APath;
    C.Transaction := T;
    T.DataBase := C;
    C.Open;
    T.StartTransaction;
    C.ExecuteDirect(ASQL);
    T.Commit;
  finally
    T.Free;
    C.Free;
  end;
end;

function TTestAppDb.TouchFile(const AName: string): string;
var
  FS: TFileStream;
begin
  Result := FDir + PathDelim + AName;
  FS := TFileStream.Create(Result, fmCreate);
  FS.Free;
end;

function TTestAppDb.SqliteHasTable(const APath, ATable: string): Boolean;
var
  C: TSQLite3Connection;
  T: TSQLTransaction;
  Q: TSQLQuery;
begin
  Result := False;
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
    C.Open;
    T.StartTransaction;
    Q.SQL.Text := 'SELECT name FROM sqlite_master WHERE type = ''table'''
      + ' AND name = :n';
    Q.Params.ParamByName('n').AsString := ATable;
    Q.Open;
    Result := not Q.EOF;
    Q.Close;
    T.Commit;
  finally
    Q.Free;
    T.Free;
    C.Free;
  end;
end;

procedure TTestAppDb.TestCreateNewDb;
begin
  AssertFalse('файла служебной базы ещё нет', FileExists(FPath));
  FDb.Open(FPath);
  AssertTrue('файл служебной базы создан', FileExists(FPath));
  AssertEquals('список «Последние» пуст', 0, Length(FDb.RecentPaths));
  AssertEquals('последней базы нет', '', FDb.GetLastDbPath);
  AssertTrue('таблица setting создана', SqliteHasTable(FPath, 'setting'));
  AssertTrue('таблица recentdb создана', SqliteHasTable(FPath, 'recentdb'));
end;

procedure TTestAppDb.TestRejectsForeignFile;
var
  Before, After: string;
  Msg: string;
begin
  WriteForeignSqlite(FPath, 'CREATE TABLE other (id INTEGER)');
  Before := ReadBytes(FPath);
  Msg := '';
  try
    FDb.Open(FPath);
    Fail('чужой файл SQLite должен отклоняться');
  except
    on E: EAppError do
      Msg := E.Message;
  end;
  AssertTrue('причина указывает путь к файлу', Pos(FPath, Msg) > 0);
  After := ReadBytes(FPath);
  AssertEquals('чужой файл не изменён', Before, After);
end;

procedure TTestAppDb.TestRejectsCorruptFile;
var
  FS: TFileStream;
  Before, After: string;
  Msg: string;
  Data: RawByteString;
begin
  Data := 'not a sqlite database file';
  FS := TFileStream.Create(FPath, fmCreate);
  try
    FS.WriteBuffer(Data[1], Length(Data));
  finally
    FS.Free;
  end;
  Before := ReadBytes(FPath);
  Msg := '';
  try
    FDb.Open(FPath);
    Fail('повреждённый файл должен отклоняться');
  except
    on E: EAppError do
      Msg := E.Message;
  end;
  AssertTrue('причина указывает путь к файлу', Pos(FPath, Msg) > 0);
  After := ReadBytes(FPath);
  AssertEquals('повреждённый файл не изменён', Before, After);
end;

procedure TTestAppDb.TestRejectsWrongSchema;
var
  Before, After: string;
begin
  WriteForeignSqlite(FPath,
    'CREATE TABLE setting (setting_id TEXT PRIMARY KEY, setting_value TEXT)');
  Before := ReadBytes(FPath);
  try
    FDb.Open(FPath);
    Fail('файл без recentdb не является служебной базой');
  except
    on E: EAppError do
      AssertTrue('причина указывает путь к файлу', Pos(FPath, E.Message) > 0);
  end;
  After := ReadBytes(FPath);
  AssertEquals('файл с неполной схемой не изменён', Before, After);
end;

procedure TTestAppDb.TestRecordOpenMovesTopAndDedupes;
var
  A, B: string;
  List: TRecentPaths;
begin
  A := TouchFile('a.db');
  B := TouchFile('b.db');
  FDb.Open(FPath);
  FDb.RecordOpen(A);
  FDb.RecordOpen(B);
  FDb.RecordOpen(A);
  List := FDb.RecentPaths;
  AssertEquals('дубликата нет', 2, Length(List));
  AssertEquals('повтор открытия поднят наверх', A, List[0]);
  AssertEquals('второй остался ниже', B, List[1]);
  AssertEquals('последняя база — повторно открытая', A, FDb.GetLastDbPath);
end;

procedure TTestAppDb.TestLastListMax10;
var
  P: array of string;
  I: Integer;
  List: TRecentPaths;
begin
  SetLength(P, 12);
  for I := 0 to High(P) do
    P[I] := TouchFile('r' + IntToStr(I) + '.db');
  FDb.Open(FPath);
  for I := 0 to High(P) do
    FDb.RecordOpen(P[I]);
  List := FDb.RecentPaths;
  AssertEquals('хранится не более 10 записей', 10, Length(List));
  for I := 0 to 9 do
    AssertEquals('новые сверху', P[11 - I], List[I]);
end;

procedure TTestAppDb.TestRecordMoveRemovesOld;
var
  A, B, C: string;
  List: TRecentPaths;
begin
  A := TouchFile('a.db');
  B := TouchFile('b.db');
  C := TouchFile('c.db');
  FDb.Open(FPath);
  FDb.RecordOpen(A);
  FDb.RecordOpen(B);
  FDb.RecordMove(A, C);
  List := FDb.RecentPaths;
  AssertEquals('прежний путь удалён, новый добавлен', 2, Length(List));
  AssertEquals('новый путь наверху', C, List[0]);
  AssertEquals('второй путь остался', B, List[1]);
  AssertEquals('последняя база — новый путь', C, FDb.GetLastDbPath);
end;

procedure TTestAppDb.TestPruneMissing;
var
  A, B, C: string;
  List: TRecentPaths;
begin
  A := TouchFile('a.db');
  B := TouchFile('b.db');
  C := TouchFile('c.db');
  FDb.Open(FPath);
  FDb.RecordOpen(A);
  FDb.RecordOpen(B);
  FDb.RecordOpen(C);
  DeleteFile(C);
  FDb.PruneMissing;
  List := FDb.RecentPaths;
  AssertEquals('отсутствующая запись удалена', 2, Length(List));
  AssertEquals('первая существующая', B, List[0]);
  AssertEquals('вторая существующая', A, List[1]);
  AssertEquals('last_db_path отсутствующей базы очищен', '', FDb.GetLastDbPath);

  DeleteFile(A);
  FDb.PruneMissing;
  List := FDb.RecentPaths;
  AssertEquals('осталась только существующая', 1, Length(List));
  AssertEquals('это b.db', B, List[0]);
end;

procedure TTestAppDb.TestStartupDbPath;
var
  A, M, Path: string;
  List: TRecentPaths;
begin
  A := TouchFile('last.db');
  M := FDir + PathDelim + 'missing.db';
  FDb.Open(FPath);
  AssertFalse('пустая служебная база требует стартовый диалог',
    FDb.StartupDbPath('', Path));

  FDb.RecordOpen(A);
  AssertTrue('существующая последняя база открывается',
    FDb.StartupDbPath('', Path));
  AssertEquals('это last.db', A, Path);

  FDb.RecordOpen(M);
  AssertTrue('при --db открывается заданная база', FDb.StartupDbPath('X:\x.db', Path));
  AssertEquals('это путь из параметра', 'X:\x.db', Path);
  List := FDb.RecentPaths;
  AssertEquals('--db не меняет список', 2, Length(List));
  AssertEquals('--db не удаляет отсутствующую запись', M, List[0]);
  AssertEquals('--db не меняет последнюю базу', M, FDb.GetLastDbPath);

  AssertFalse('без --db отсутствующая последняя база даёт стартовый диалог',
    FDb.StartupDbPath('', Path));
  List := FDb.RecentPaths;
  AssertEquals('отсутствующая запись удалена проверкой', 1, Length(List));
  AssertEquals('осталась существующая', A, List[0]);
  AssertEquals('last_db_path очищен', '', FDb.GetLastDbPath);
end;

procedure TTestAppDb.TestRemoveFromLastList;
var
  A, B: string;
  List: TRecentPaths;
begin
  A := TouchFile('a.db');
  B := TouchFile('b.db');
  FDb.Open(FPath);
  FDb.RecordOpen(A);
  FDb.RecordOpen(B);
  FDb.RemoveRecent(B);
  List := FDb.RecentPaths;
  AssertEquals('запись удалена из списка', 1, Length(List));
  AssertEquals('осталась первая', A, List[0]);
  AssertEquals('last_db_path удалённой записи очищен', '', FDb.GetLastDbPath);
end;

procedure TTestAppDb.TestTouchLastListIfPresent;
var
  A, B, C: string;
  List: TRecentPaths;
begin
  A := TouchFile('a.db');
  B := TouchFile('b.db');
  C := TouchFile('c.db');
  FDb.Open(FPath);
  FDb.RecordOpen(A);
  FDb.RecordOpen(B);
  FDb.TouchRecentIfPresent(A);
  List := FDb.RecentPaths;
  AssertEquals('запись поднята наверх', A, List[0]);
  AssertEquals('другая запись осталась', B, List[1]);
  AssertEquals('last_db_path не изменён', B, FDb.GetLastDbPath);
  FDb.TouchRecentIfPresent(C);
  List := FDb.RecentPaths;
  AssertEquals('отсутствующая запись не добавлена', 2, Length(List));
  AssertEquals('last_db_path по-прежнему не изменён', B, FDb.GetLastDbPath);
end;

procedure TTestAppDb.TestPruneClearsLastOutsideList;
begin
  FDb.Open(FPath);
  FDb.SetLastDbPath(FDir + PathDelim + 'gone.db');
  FDb.PruneMissing;
  AssertEquals('отсутствующий last_db_path очищен', '', FDb.GetLastDbPath);
end;

initialization
  RegisterTest(TTestAppDb);
end.
