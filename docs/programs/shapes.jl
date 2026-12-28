# Multiple dispatch on values whose types are only known when the program runs.
abstract type Shape end
struct Circle <: Shape
    radius::Float64
end
struct Rectangle <: Shape
    width::Float64
    height::Float64
end

area(c::Circle) = pi * c.radius^2
area(r::Rectangle) = r.width * r.height
label(c::Circle) = "circle of radius $(c.radius)"
label(r::Rectangle) = "$(r.width) by $(r.height) rectangle"

function main(n::Int64)
    shapes = Any[isodd(i) ? Circle(i) : Rectangle(i, i + 1) for i in 1:n]
    for shape in shapes
        println(rpad(label(shape), 24), round(area(shape); digits = 3))
    end
    println("total ", round(sum(area, shapes); digits = 3))
end
