fn main() {
    let mut value = 41;
    value += 1;
    println!("{value}");
}
#[test]
fn value_test() {
    let mut value = 41;
    value += 1;
    assert_eq!(value, 42);
}
