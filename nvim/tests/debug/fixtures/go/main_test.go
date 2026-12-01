package main
import "testing"
func TestValue(t *testing.T) {
    value := 41
    value += 1
    if value != 42 { t.Fatal(value) }
}
