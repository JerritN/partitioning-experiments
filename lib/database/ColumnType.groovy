package database

enum ColumnType {
    INTEGER('INTEGER'), REAL('REAL'), TEXT('TEXT'), BOOLEAN('INTEGER'), JSON('TEXT')

    final String storage
    ColumnType(String storage) { this.storage = storage }
}
