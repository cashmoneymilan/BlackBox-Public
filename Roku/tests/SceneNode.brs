function testNode(kind as string) as object
    return {
        kind:kind
        children:[]
        createChild:function(k)
            child=testNode(k)
            m.children.push(child)
            return child
        end function
        getChildCount:function()
            return m.children.count()
        end function
        removeChildrenIndex:sub(n,start)
            m.children=[]
        end sub
    }
end function
